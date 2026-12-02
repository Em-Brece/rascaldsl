package objectilang

import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.runBlocking
import objectilang.service.ObjectilangService
import objectilang.ui.MainWindow
import kotlin.system.exitProcess

/**
 * Sin argumentos abre la interfaz grafica.
 * Con `--abrir <archivo.ol>` abre la interfaz y ejecuta ese archivo de inmediato.
 * Con `--cli <archivo.ol>` ejecuta el archivo y muestra el resultado en la consola
 * (util para probar sin interfaz):  gradlew run --args="--cli ../instance/snippet1.ol"
 */
fun main(args: Array<String>) {
    if (args.size >= 2 && args[0] == "--cli") {
        cli(args[1])
        exitProcess(0)
    }
    val inicial = if (args.size >= 2 && args[0] == "--abrir") java.io.File(args[1]).absoluteFile.normalize().path else ""
    application {
        Window(
            onCloseRequest = ::exitApplication,
            title = "Objectilang",
            state = rememberWindowState(width = 1000.dp, height = 800.dp)
        ) {
            MainWindow(inicial)
        }
    }
}

private fun cli(ruta: String) {
    val r = runBlocking { ObjectilangService().run(ruta) }
    fun estado(ok: Boolean) = if (ok) "ok" else "fail"
    println("Archivo:    ${r.module}  (${r.tiempoMs} ms)")
    println("Parser:     ${estado(r.parseOk)}")
    if (r.parseOk) {
        println("Tipos:      ${estado(r.typeCheckOk)}")
        println("Existencia: ${estado(r.semanticOk)}")
    }
    if (r.error.isNotBlank()) println("Error:\n${r.error}")
    r.parseError?.let { println("Error de Rascal: ${it.rascal}") }
    if (r.modules.isNotEmpty()) {
        println("Módulos:")
        r.modules.forEach { println("  - [${it.tipo}] ${it.nombre} (línea ${it.linea}): ${it.firma}") }
    }
    if (r.estadisticas.isNotEmpty()) println("Estadísticas: ${r.estadisticas}")
    (r.typeErrors + r.semanticErrors).forEach { println("  ! $it") }
    println("AST exportado: ${if (r.ast != null) "sí" else "no"}")
}
