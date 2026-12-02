module Exportar

// Exporta un programa Objectilang (su AST) a JSON para la aplicacion Kotlin.
// Todas las funciones reciben el arbol de parsing ya desambiguado y devuelven texto JSON,
// para que RunnerJson no tenga que importar a la vez AST y Syntax (comparten nombres).

import AST;
import ParseTree;
import Generator;
import lang::json::IO;
import Node;
import List;
import String;

ObjModule aAST(Tree t) = implode(#ObjModule, t);

// ---------- utilidades JSON ----------
str esc(str s) =
  replaceAll(replaceAll(replaceAll(replaceAll(replaceAll(
    s, "\\", "\\\\"), "\"", "\\\""), "\r", ""), "\n", "\\n"), "\t", "\\t");

str jStr(str s) = "\"<esc(s)>\"";
str jArr(list[str] xs) = "[<intercalate(",", xs)>]";
str jStrs(list[str] xs) = jArr([jStr(x) | x <- xs]);
str jObj(lrel[str, str] campos) = "{<intercalate(",", ["<jStr(k)>:<v>" | <k, v> <- campos])>}";

// ---------- AST completo ----------
// Se quitan las ubicaciones (src) para que el JSON solo tenga la estructura del lenguaje.
str astJSON(Tree t) = asJSON(unsetRec(aAST(t)), explicitConstructorNames = true);

// ---------- Modulos del archivo ----------
// Cada declaracion de primer nivel es un "modulo": objetos, metodos, metodos de objeto y variables.
int lineaDe(value v) = (node n := v && n.src? && loc l := n.src) ? l.begin.line : 0;

str firmaMetodo(list[Params] ps, Tipo t) =
  "(" + intercalate("", [generate(p) | p <- ps]) + "): " + generate(t);

int sentencias(Program p) = size([s | /Sentencia s := p]);

str modulo(str tipo, str nombre, int linea, str firma, list[str] detalles) =
  jObj([<"tipo", jStr(tipo)>, <"nombre", jStr(nombre)>, <"linea", "<linea>">,
        <"firma", jStr(firma)>, <"detalles", jStrs(detalles)>]);

str modulosJSON(Tree t) {
  ObjModule m = aAST(t);
  // metodos definidos con  X.m = method(...)  agrupados por objeto
  map[str, list[str]] metodosDe = ();
  for (/memberDef(str x, fobject(str n, list[Params] ps, Tipo ty, _)) := m)
    metodosDe[x] = (metodosDe[x] ? []) + ["<n><firmaMetodo(ps, ty)>"];

  list[str] res = [];
  for (Declaracion d <- m.declaraciones) {
    int linea = lineaDe(d);
    switch (d) {
      case declInic(inicializar(obj(str n), list[Atribute] atrs, list[CtorParams] ctor, list[Extiende] ext)): {
        list[str] det = ["parametros de tipo: <generate(a)>" | a <- atrs]
                      + ["extiende: <generate(p)>" | extiende(Tipo p) <- ext]
                      + ["campo: <generate(p)>" | ctorParams(params(ps)) <- ctor, p <- ps]
                      + ["metodo: <x>" | x <- metodosDe[n] ? []];
        res += [modulo("objeto", n, linea, generate(d), det)];
      }
      case declInic(memberDef(str x, fobject(str n, list[Params] ps, Tipo ty, list[Program] cuerpo))):
        res += [modulo("metodo de objeto", "<x>.<n>", linea, "<x>.<n> = method<firmaMetodo(ps, ty)>",
                       ["objeto: <x>"] + ["sentencias: <sentencias(p)>" | p <- cuerpo]
                       + (cuerpo == [] ? ["sin cuerpo (declaracion)"] : []))];
      case declInic(varDecl(vars(str md, str n, list[Tipo] ts, Exp e))):
        res += [modulo(md == "var" ? "variable (var)" : "valor (val)", n, linea, generate(d),
                       ["tipo declarado: <generate(t)>" | t <- ts])];
      case declFnew(fnew(str n, list[Firma] fs, Program p)):
        res += [modulo("metodo", n, linea,
                       "method <n>" + intercalate("", [generate(f) | f <- fs]),
                       ["sentencias: <sentencias(p)>"]
                       + ["metodos anidados: <intercalate(", ", ns)>" | ns := [k | /fnew(str k, _, _) := p], ns != []]
                       + (n == "main" ? ["punto de entrada del programa"] : []))];
    }
  }
  return jArr(res);
}

// ---------- Estadisticas ----------
str estadisticasJSON(Tree t, int ambiguedades) {
  ObjModule m = aAST(t);
  return jObj([
    <"objetos",             "<size([x | /x:inicializar(_, _, _, _) := m])>">,
    <"metodos",             "<size([x | /x:fnew(_, _, _) := m])>">,
    <"metodos de objeto",   "<size([x | /x:memberDef(_, _) := m])>">,
    <"overrides",           "<size([x | /x:ovri(_, _, _) := m])>">,
    <"variables",           "<size([x | /x:vars(_, _, _, _) := m])>">,
    <"sentencias",          "<size([x | /Sentencia x := m])>">,
    <"instanciaciones",     "<size([x | /Inst x := m])>">,
    <"ambiguedades resueltas", "<ambiguedades>">
  ]);
}

// ---------- Codigo generado ----------
str codigoGenerado(Tree t) = generate(aAST(t));
