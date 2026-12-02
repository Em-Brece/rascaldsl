package objectilang.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/**
 * Resultado que produce src/main/rascal/RunnerJson.rsc en formato JSON.
 * Los nombres de los campos deben coincidir exactamente con las claves de ese JSON.
 */
@Serializable
data class RunResult(
    val success: Boolean = false,
    val module: String = "",
    val parseOk: Boolean = false,
    val typeCheckOk: Boolean = false,
    val semanticOk: Boolean = false,
    val typeErrors: List<String> = emptyList(),
    val semanticErrors: List<String> = emptyList(),
    val output: List<String> = emptyList(),
    val error: String = "",
    val codigoFormateado: String = "",
    val resumen: String = "",
    /** Detalle del error de sintaxis que reporta Rascal (solo si parseOk = false). */
    val parseError: ParseErrorInfo? = null,
    /** Declaraciones de primer nivel del archivo: objetos, metodos, metodos de objeto y variables. */
    val modules: List<ModuleInfo> = emptyList(),
    /** Conteos sobre el AST (objetos, metodos, sentencias, ...). */
    val estadisticas: Map<String, Int> = emptyMap(),
    /** AST completo del programa, tal como lo exporta Rascal. */
    val ast: JsonElement? = null,
    /** Tiempo que tardo Rascal, medido desde Kotlin (no viene en el JSON). */
    val tiempoMs: Long = 0
)

@Serializable
data class ParseErrorInfo(
    val linea: Int = 0,
    val columna: Int = 0,
    val textoLinea: String = "",
    val rascal: String = ""
)

@Serializable
data class ModuleInfo(
    val tipo: String = "",
    val nombre: String = "",
    val linea: Int = 0,
    val firma: String = "",
    val detalles: List<String> = emptyList()
)
