package objectilang.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import objectilang.model.ModuleInfo
import objectilang.model.RunResult
import objectilang.service.ObjectilangService
import java.io.File
import javax.swing.JFileChooser
import javax.swing.filechooser.FileNameExtensionFilter

private val Green   = Color(0xFF66BB6A)
private val Red     = Color(0xFFEF5350)
private val Yellow  = Color(0xFFFFCA28)
private val Blue    = Color(0xFF90CAF9)
private val Bg      = Color(0xFF1E1E1E)
private val Surface = Color(0xFF2D2D2D)
private val TextC   = Color(0xFFEEEEEE)
private val Muted   = Color(0xFF9E9E9E)

private val prettyJson = Json { prettyPrint = true }

@Composable
fun MainWindow(archivoInicial: String = "") {
    val service = remember { ObjectilangService() }
    val scope = rememberCoroutineScope()

    var filePath by remember { mutableStateOf(archivoInicial) }
    var result by remember { mutableStateOf<RunResult?>(null) }
    var running by remember { mutableStateOf(false) }

    fun correr() {
        scope.launch {
            running = true
            result = service.run(filePath.trim())
            running = false
        }
    }

    // con --abrir <archivo> se ejecuta apenas abre la ventana
    LaunchedEffect(Unit) { if (archivoInicial.isNotBlank()) correr() }

    Column(
        modifier = Modifier.fillMaxSize().background(Bg).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Text("Objectilang — Runner", color = TextC, fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        Text("Proyecto: ${service.projectRoot.absolutePath}", color = Muted, fontSize = 12.sp)

        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = filePath,
                onValueChange = { filePath = it },
                label = { Text("Archivo .ol", color = Color.Gray) },
                modifier = Modifier.weight(1f),
                singleLine = true,
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = TextC, unfocusedTextColor = TextC,
                    focusedBorderColor = Blue, unfocusedBorderColor = Color.Gray
                ),
                textStyle = LocalTextStyle.current.copy(fontFamily = FontFamily.Monospace)
            )
            Button(
                onClick = {
                    val inicio = service.projectRoot.resolve("instance").takeIf { it.isDirectory }
                        ?: File(System.getProperty("user.home"))
                    val chooser = JFileChooser().apply {
                        fileFilter = FileNameExtensionFilter("Programas Objectilang (*.ol)", "ol")
                        currentDirectory = inicio
                    }
                    if (chooser.showOpenDialog(null) == JFileChooser.APPROVE_OPTION)
                        filePath = chooser.selectedFile.absolutePath
                },
                colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF455A64))
            ) { Text("Buscar") }
            Button(
                onClick = { correr() },
                enabled = filePath.isNotBlank() && !running,
                colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF1565C0))
            ) {
                if (running) CircularProgressIndicator(modifier = Modifier.size(18.dp), color = TextC, strokeWidth = 2.dp)
                else Text("Correr")
            }
        }
        if (running) Text("Ejecutando Rascal (parser, chequeo de tipos y exportación del AST)…", color = Muted, fontSize = 12.sp)

        result?.let { r ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Surface, RoundedCornerShape(8.dp))
                    .padding(16.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Resultado(r)
            }
        }
    }
}

@Composable
private fun Resultado(r: RunResult) {
    // ---- estado general ----
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        StatusChip("Parser", r.parseOk, Red)
        StatusChip("Tipos", r.typeCheckOk, Yellow)
        StatusChip("Existencia", r.semanticOk, Yellow)
        if (r.module.isNotBlank()) Text(r.module, color = Blue, fontFamily = FontFamily.Monospace)
        if (r.tiempoMs > 0) Text("${r.tiempoMs} ms", color = Muted, fontSize = 12.sp)
    }
    if (r.resumen.isNotBlank()) Text(r.resumen, color = Muted, fontFamily = FontFamily.Monospace, fontSize = 12.sp)

    // ---- error de sintaxis o error general ----
    if (r.error.isNotBlank()) {
        val detalle = r.parseError?.let { "\n\nError de Rascal: ${it.rascal}" } ?: ""
        SectionBox(if (r.parseOk) "Error" else "Parser: FAIL", r.error + detalle, Red)
    }

    // ---- modulos del archivo ----
    if (r.modules.isNotEmpty()) {
        Titulo("Módulos del archivo (${r.modules.size})", Blue)
        r.modules.forEach { ModuleCard(it) }
    }

    // ---- estadisticas ----
    if (r.estadisticas.isNotEmpty()) {
        Titulo("Estadísticas", Blue)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            r.estadisticas.forEach { (k, v) ->
                Box(Modifier.background(Blue.copy(alpha = 0.1f), RoundedCornerShape(4.dp)).padding(horizontal = 8.dp, vertical = 4.dp)) {
                    Text("$k: $v", color = TextC, fontSize = 12.sp)
                }
            }
        }
    }

    if (r.typeErrors.isNotEmpty()) SectionBox("Errores de tipos", r.typeErrors.joinToString("\n"), Yellow)
    if (r.semanticErrors.isNotEmpty()) SectionBox("Elementos inexistentes", r.semanticErrors.joinToString("\n"), Yellow)

    if (r.codigoFormateado.isNotBlank()) SectionBox("Código generado", r.codigoFormateado, Green)

    r.ast?.let { ast -> AstBox(ast) }
}

@Composable
private fun ModuleCard(m: ModuleInfo) {
    Column(
        modifier = Modifier.fillMaxWidth().background(Bg, RoundedCornerShape(6.dp)).padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.background(Blue.copy(alpha = 0.2f), RoundedCornerShape(4.dp)).padding(horizontal = 6.dp, vertical = 2.dp)) {
                Text(m.tipo, color = Blue, fontSize = 11.sp)
            }
            Text(m.nombre, color = TextC, fontWeight = FontWeight.SemiBold)
            Text("línea ${m.linea}", color = Muted, fontSize = 11.sp)
        }
        Text(m.firma, color = TextC, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
        m.detalles.forEach { Text("• $it", color = Muted, fontSize = 12.sp) }
    }
}

@Composable
private fun AstBox(ast: JsonElement) {
    var visible by remember(ast) { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Titulo("AST exportado (JSON)", Blue)
        TextButton(onClick = { visible = !visible }) { Text(if (visible) "Ocultar" else "Mostrar", color = Blue) }
    }
    if (visible) SectionBox("", prettyJson.encodeToString(JsonElement.serializer(), ast), Blue, alto = 400)
}

@Composable
private fun Titulo(texto: String, color: Color) = Text(texto, color = color, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)

@Composable
private fun StatusChip(label: String, ok: Boolean, failColor: Color) {
    val color = if (ok) Green else failColor
    Box(Modifier.background(color.copy(alpha = 0.2f), RoundedCornerShape(4.dp)).padding(horizontal = 10.dp, vertical = 4.dp)) {
        Text("$label: ${if (ok) "OK" else "FAIL"}", color = color, fontSize = 12.sp)
    }
}

@Composable
private fun SectionBox(title: String, content: String, color: Color, alto: Int = 220) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (title.isNotBlank()) Titulo(title, color)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(color.copy(alpha = 0.07f), RoundedCornerShape(4.dp))
                .heightIn(max = alto.dp)
                .verticalScroll(rememberScrollState())
                .padding(10.dp)
        ) {
            SelectionContainer {
                Text(content, color = TextC, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
            }
        }
    }
}
