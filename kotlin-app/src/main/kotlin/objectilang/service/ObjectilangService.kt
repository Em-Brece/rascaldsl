package objectilang.service

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import objectilang.model.RunResult
import java.io.File
import java.nio.file.Files
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Servicio que conecta la interfaz con el lenguaje definido en Rascal
 * (equivale al VeriLangService.kt del enunciado).
 *
 * Para cada archivo .ol:
 *   1. lanza Rascal como subproceso:  RunnerJson <archivo.ol> <salida.json>
 *   2. RunnerJson parsea, chequea los tipos y exporta el AST a <salida.json>
 *   3. este servicio abre ese archivo JSON y lo convierte en un [RunResult]
 *
 * Estructura esperada (este repositorio):
 *   rascaldsl/
 *   ├── pom.xml                       dependencias de Rascal (rascal, typepal)
 *   ├── src/main/rascal/RunnerJson.rsc
 *   └── kotlin-app/                   esta aplicacion
 *
 * Los jars de Rascal y TypePal se buscan en el repositorio local de Maven (~/.m2), que se llena
 * con `mvn compile` en la raiz del proyecto. Se pueden indicar a mano con las variables de entorno
 * RASCAL_JAR y TYPEPAL_JAR, y la raiz del proyecto con OBJECTILANG_HOME.
 */
class ObjectilangService {

    companion object {
        const val RASCAL_VERSION = "0.43.0"
        const val TYPEPAL_VERSION = "0.17.4"
        const val RUNNER = "RunnerJson"
        const val TIMEOUT_SEGUNDOS = 300L
    }

    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    /** Raiz del proyecto Rascal: el primer directorio hacia arriba con pom.xml y RunnerJson.rsc. */
    val projectRoot: File by lazy {
        System.getenv("OBJECTILANG_HOME")?.let { return@lazy File(it).canonicalFile }
        var dir: File? = File(System.getProperty("user.dir")).canonicalFile
        while (dir != null) {
            if (dir.resolve("pom.xml").exists() && dir.resolve("src/main/rascal/$RUNNER.rsc").exists()) return@lazy dir
            dir = dir.parentFile
        }
        File(System.getProperty("user.dir")).resolve("..").canonicalFile
    }

    private val m2: File get() = File(System.getProperty("user.home")).resolve(".m2/repository/org/rascalmpl")

    /** Busca el jar de la version indicada; si no esta, el de la version mas reciente disponible. */
    private fun buscarJar(envVar: String, artefacto: String, version: String): File {
        System.getenv(envVar)?.let { return File(it) }
        val exacto = m2.resolve("$artefacto/$version/$artefacto-$version.jar")
        if (exacto.exists()) return exacto
        val otro = m2.resolve(artefacto).listFiles()
            ?.sortedByDescending { it.name }
            ?.map { it.resolve("$artefacto-${it.name}.jar") }
            ?.firstOrNull { it.exists() }
        return otro ?: exacto
    }

    val rascalJar: File get() = buscarJar("RASCAL_JAR", "rascal", RASCAL_VERSION)
    val typepalJar: File get() = buscarJar("TYPEPAL_JAR", "typepal", TYPEPAL_VERSION)

    /** Ejecuta el archivo en un hilo de I/O para no bloquear la interfaz. */
    suspend fun run(filePath: String): RunResult = withContext(Dispatchers.IO) {
        val archivo = File(filePath).absoluteFile.normalize()
        if (!archivo.exists()) return@withContext RunResult(error = "No existe el archivo: $archivo")

        val salida = Files.createTempFile("objectilang-", ".json").toFile()
        try {
            val t0 = System.currentTimeMillis()
            val stdout = ejecutarRascal(archivo, salida)
            val ms = System.currentTimeMillis() - t0

            // El resultado se lee del archivo JSON que escribio Rascal; si no existe,
            // se intenta encontrar el JSON en la salida estandar.
            val texto = salida.readText(Charsets.UTF_8).ifBlank { extraerJson(stdout) ?: "" }
            if (texto.isBlank())
                return@withContext RunResult(error = "Rascal no produjo JSON.\n$stdout", tiempoMs = ms)

            json.decodeFromString<RunResult>(texto).copy(tiempoMs = ms)
        } catch (e: Exception) {
            RunResult(error = e.message ?: e.toString())
        } finally {
            salida.delete()
        }
    }

    private fun ejecutarRascal(archivo: File, salida: File): String {
        if (!rascalJar.exists())
            throw RuntimeException(
                "No se encontró el jar de Rascal ($rascalJar).\n" +
                "Ejecute `mvn compile` en ${projectRoot.absolutePath} o defina la variable RASCAL_JAR."
            )
        if (!typepalJar.exists())
            throw RuntimeException(
                "No se encontró el jar de TypePal ($typepalJar).\n" +
                "Ejecute `mvn compile` en ${projectRoot.absolutePath} o defina la variable TYPEPAL_JAR."
            )

        val cmd = listOf(
            File(System.getProperty("java.home"), "bin/java").absolutePath,
            "-Xss64m",
            "-Dfile.encoding=UTF-8",
            "-cp", listOf(rascalJar.absolutePath, typepalJar.absolutePath).joinToString(File.pathSeparator),
            "org.rascalmpl.shell.RascalShell",
            RUNNER,
            archivo.absolutePath,
            salida.absolutePath
        )

        // Rascal se ejecuta desde la raiz del proyecto: ahi lee pom.xml para encontrar src/main/rascal
        val process = ProcessBuilder(cmd).directory(projectRoot).start()
        process.outputStream.close()

        // stdout y stderr en hilos separados para evitar bloqueos
        val pool = Executors.newFixedThreadPool(2)
        val out = pool.submit<String> { process.inputStream.bufferedReader(Charsets.UTF_8).readText() }
        val err = pool.submit<String> { process.errorStream.bufferedReader(Charsets.UTF_8).readText() }
        pool.shutdown()

        if (!process.waitFor(TIMEOUT_SEGUNDOS, TimeUnit.SECONDS)) {
            process.destroyForcibly()
            throw RuntimeException("Rascal tardó más de $TIMEOUT_SEGUNDOS s y fue detenido")
        }
        val stdout = out.get()
        val stderr = err.get()
        if (process.exitValue() != 0 && salida.length() == 0L && extraerJson(stdout) == null)
            throw RuntimeException("Error de Rascal (código ${process.exitValue()}):\n$stderr\n$stdout")
        return stdout
    }

    /** Primer objeto JSON de la salida que tenga la clave "success" (el que produce RunnerJson). */
    private fun extraerJson(salida: String): String? {
        var start = 0
        while (true) {
            val brace = salida.indexOf('{', start)
            if (brace == -1) return null
            var depth = 0; var inStr = false; var esc = false; var end = -1
            for (i in brace until salida.length) {
                val c = salida[i]
                if (esc) { esc = false; continue }
                if (c == '\\' && inStr) { esc = true; continue }
                if (c == '"') { inStr = !inStr; continue }
                if (!inStr) {
                    if (c == '{') depth++
                    else if (c == '}') { depth--; if (depth == 0) { end = i; break } }
                }
            }
            if (end != -1) {
                val candidato = salida.substring(brace, end + 1)
                try {
                    val e = Json.parseToJsonElement(candidato)
                    if (e is JsonObject && e.containsKey("success")) return candidato
                } catch (_: Exception) {}
            }
            start = brace + 1
        }
    }
}
