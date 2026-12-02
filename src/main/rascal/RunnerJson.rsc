module RunnerJson

// Punto de entrada que usa la aplicacion Kotlin:
//   RunnerJson <archivo.ol> [salida.json]
// Parsea el archivo, chequea los tipos, exporta el AST y escribe UN objeto JSON en <salida.json>
// (y tambien lo imprime). La forma del JSON coincide con kotlin-app/.../model/RunResult.kt.

import IO;
import List;
import String;
import Message;
import ParseTree;
import Parser;
import Desambiguar;
import Checker;
import Exportar;

// Errores de "lo que se usa debe existir" (regla del Proyecto 3); el resto son de tipos.
bool esSemantico(str m) =
  startsWith(m, "Undefined") || startsWith(m, "Double declaration")
  || contains(m, "no tiene un") || contains(m, "no tiene campos") || contains(m, "Herencia c")
  || contains(m, "sobrescribir") || contains(m, "ya fue definido") || contains(m, "repetido")
  || contains(m, "Solo se puede extender");

str conLinea(Message m) = "línea <m.at.begin.line>: <m.msg>";

loc ubicacion(str ruta) {
  str r = replaceAll(ruta, "\\", "/");
  if (startsWith(r, "/") || (size(r) > 1 && r[1] == ":")) return |file:///| + r;
  return |cwd:///| + r;
}

str resultado(lrel[str, str] campos) = jObj(campos);

void responder(loc salida, str json) {
  if (salida != |unknown:///|) writeFile(salida, json);
  println(json);
}

str fallo(str archivo, str err) = resultado([
  <"success", "false">, <"module", jStr(archivo)>, <"parseOk", "false">,
  <"typeCheckOk", "false">, <"semanticOk", "false">, <"error", jStr(err)>]);

int main(list[str] args) {
  if (args == []) {
    println(fallo("", "Uso: RunnerJson \<archivo.ol\> [salida.json]"));
    return 1;
  }
  loc archivo = ubicacion(args[0]);
  loc salida = size(args) > 1 ? ubicacion(args[1]) : |unknown:///|;
  str nombre = archivo.file;

  list[str] lineas;
  try {
    lineas = readFileLines(archivo);
  } catch e: {
    responder(salida, fallo(nombre, "No se pudo leer el archivo: <e>"));
    return 1;
  }

  // ---------- Parser ----------
  Tree arbol;
  try {
    arbol = parsear(archivo);
  } catch ParseError(loc l): {
    int ln = l.begin.line;
    str texto = (ln >= 1 && ln <= size(lineas)) ? lineas[ln - 1] : "";
    str marca = left("", l.begin.column) + "^";
    responder(salida, resultado([
      <"success", "false">, <"module", jStr(nombre)>, <"parseOk", "false">,
      <"typeCheckOk", "false">, <"semanticOk", "false">,
      <"error", jStr("Error de sintaxis en la línea <ln>, columna <l.begin.column + 1>\n<texto>\n<marca>")>,
      <"parseError", jObj([<"linea", "<ln>">, <"columna", "<l.begin.column + 1>">,
                           <"textoLinea", jStr(texto)>, <"rascal", jStr("ParseError(<l>)")>])>,
      <"estadisticas", jObj([<"lineas", "<size(lineas)>">])>
    ]));
    return 0;
  } catch e: {
    responder(salida, fallo(nombre, "Error de Rascal al parsear: <e>"));
    return 1;
  }

  try {
    int ambiguedades = size([a | /a:amb(_) := arbol]);
    Tree limpio = desambiguar(arbol);

    // ---------- Chequeo de tipos (TypePal) ----------
    list[Message] msgs = [m | m <- modeloDesdeArbol(limpio).messages, m is error];
    list[Message] ordenados = sort(msgs, bool(Message a, Message b) { return a.at.begin.line < b.at.begin.line; });
    list[str] semanticos = [conLinea(m) | m <- ordenados, esSemantico(m.msg)];
    list[str] tipos      = [conLinea(m) | m <- ordenados, !esSemantico(m.msg)];

    // ---------- AST, modulos y codigo ----------
    str codigo = codigoGenerado(limpio);
    str modulos = modulosJSON(limpio);
    bool ok = semanticos == [] && tipos == [];

    responder(salida, resultado([
      <"success", "<ok>">, <"module", jStr(nombre)>, <"parseOk", "true">,
      <"typeCheckOk", "<tipos == []>">, <"semanticOk", "<semanticos == []>">,
      <"typeErrors", jStrs(tipos)>, <"semanticErrors", jStrs(semanticos)>,
      <"output", jStrs(split("\n", codigo))>,
      <"error", jStr("")>,
      <"codigoFormateado", jStr(codigo)>,
      <"resumen", jStr("<nombre>: <size(lineas)> líneas, <size(msgs)> error(es) de chequeo")>,
      <"modules", modulos>,
      <"estadisticas", estadisticasJSON(limpio, ambiguedades)>,
      <"ast", astJSON(limpio)>
    ]));
    return 0;
  } catch e: {
    responder(salida, resultado([
      <"success", "false">, <"module", jStr(nombre)>, <"parseOk", "true">,
      <"typeCheckOk", "false">, <"semanticOk", "false">,
      <"error", jStr("Error interno de Rascal: <e>")>]));
    return 1;
  }
}
