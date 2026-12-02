module Pruebas

// Pruebas del chequeador: cada archivo .ol tiene la lista de errores esperados
// (linea y un fragmento del mensaje). Una prueba pasa si aparecen exactamente esos errores.
//   import Pruebas;
//   main([]);

import IO;
import List;
import String;
import Node;
import Message;
import ParseTree;
import Parser;
import Checker;
import Implode;

alias Esperado = tuple[int linea, str texto];

map[str, list[Esperado]] esperados = (
  "snippet1": [],
  "snippet2": [],
  "snippet3": [],
  "snippet4": [<2, "`a`">, <2, "`a`">, <2, "`b`">, <2, "`b`">, <3, "`ratings`">],

  // 1. palabras reservadas
  "reservadas_to":  [<2, "ParseError">],
  "reservadas_int": [<1, "ParseError">],
  // 2. asignaciones
  "asignaciones": [],
  // 3 y 6. accesos a campos y metodos
  "miembros": [<9, "w se declar">, <10, "Se esperaba `Int`">, <11, "llamado fly">, <12, "llamado color">,
               <14, "es val">, <15, "campo age">, <18, "no existe foo">],
  // 4. val / var
  "val_var":   [<2, "a se declar">, <3, "b se declar">, <5, "reasignar `c`">, <7, "asignar `Bool` a d">],
  "val_param": [<3, "reasignar `n`">, <7, "reasignar `i`">],
  // 5. genericos
  "genericos": [<5, "covariante +A">, <6, "contravariante -B">, <8, "espera 1 argumento(s) de tipo y recibi">,
                <9, "Dog no es gen">, <10, "requiere 1 argumento">, <12, "Box[Animal]">, <13, "List[Int]">],
  // 7. override
  "overrides": [<11, "sobrescribir eat">, <14, "debe recibir 1">, <17, "no es subtipo">,
                <20, "cuerpo del override">, <27, "debe aceptar `Animal`">],
  // 8. elementos inexistentes
  "inexistentes": [<1, "`Gato`">, <1, "Double declaration">, <2, "Solo se puede extender">, <3, "Double declaration">,
                   <4, "`Perro`">, <6, "`Foo`">, <7, "`noExiste`">, <8, "`y`">, <9, "`zz`">, <10, "`Nada`">],
  "ciclo":     [<1, "Herencia c">, <2, "Herencia c">],
  "retorno":   [<2, "debe devolver `Bool`">, <5, "Se esperaba `Int`">]
);

// Mensajes del chequeador para un archivo; un error de sintaxis se reporta como "ParseError".
list[Esperado] mensajes(loc f) {
  try {
    TModel m = modeloDesdeArbol(parsear(f));
    return [<x.at.begin.line, x.msg> | Message x <- m.messages];
  } catch ParseError(loc l): {
    return [<l.begin.line, "ParseError">];
  }
}

bool probar(loc f) {
  str n = f.file[..-3];
  list[Esperado] obtenidos = mensajes(f);
  list[Esperado] esp = (n in esperados) ? esperados[n] : [];
  list[Esperado] faltan = [e | e <- esp, !any(x <- obtenidos, x.linea == e.linea, contains(x.texto, e.texto))];
  bool ok = faltan == [] && size(obtenidos) == size(esp);
  println("<ok ? "OK   " : "FALLA"> <f.file> (<size(obtenidos)> mensaje(s))");
  if (!ok) {
    for (x <- sort(obtenidos)) println("        obtenido <x.linea>: <x.texto>");
    for (e <- faltan) println("        FALTA    <e.linea>: <e.texto>");
  }
  return ok;
}

// Las asignaciones deben derivarse como asig (no como igualdad), tambien en el cuerpo de for/if.
bool probarAsignaciones() {
  value ast = cargar(|cwd:///instance/pruebas/asignaciones.ol|);
  int asigs = size([x | /node x := ast, getName(x) == "asig"]);
  int igualdades = size([x | /node x := ast, getName(x) == "expEq"]);
  bool ok = asigs == 5 && igualdades == 1;
  println("<ok ? "OK   " : "FALLA"> AST de asignaciones.ol: <asigs> asig (esperadas 5), <igualdades> igualdad (esperada 1)");
  return ok;
}

int main(list[str] args) {
  list[loc] archivos = [|cwd:///instance/<n>.ol| | n <- ["snippet1", "snippet2", "snippet3", "snippet4"]]
                     + sort([x | x <- |cwd:///instance/pruebas|.ls, x.extension == "ol"]);
  list[bool] res = [probar(f) | f <- archivos] + [probarAsignaciones()];
  int fallas = size([r | r <- res, !r]);
  println("\n<size(res) - fallas>/<size(res)> pruebas correctas");
  return fallas;
}
