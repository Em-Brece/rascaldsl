module Checker

extend analysis::typepal::TypePal;

import Syntax;
import ParseTree;
import List;
import Set;
import Message;
import Desambiguar;

// ============================================================
// Tipos del lenguaje
// ============================================================
data AType
  = intType() | boolType() | stringType() | charType() | unitType() | anyType() | rangeType()
  | tupleType(list[AType] ts)
  | fnType(list[AType] params, AType ret)
  | typeParamType(str name)
  | objType(str name, list[AType] args);

str prettyAType(intType())        = "Int";
str prettyAType(boolType())       = "Bool";
str prettyAType(stringType())     = "String";
str prettyAType(charType())       = "Char";
str prettyAType(unitType())       = "Unit";
str prettyAType(anyType())        = "?";
str prettyAType(rangeType())      = "Range";
str prettyAType(tupleType(ts))    = "(<intercalate(", ", [prettyAType(t) | t <- ts])>)";
str prettyAType(fnType(ps, r))    = "(<intercalate(", ", [prettyAType(p) | p <- ps])>): <prettyAType(r)>";
str prettyAType(typeParamType(n)) = n;
str prettyAType(objType(n, []))   = n;
default str prettyAType(objType(n, xs)) = "<n>[<intercalate(", ", [prettyAType(x) | x <- xs])>]";

// valId: no se puede reasignar (val, parametros sin modificador, variables de ciclo)
// varId: se puede reasignar
data IdRole = valId() | varId() | objectId() | methodId();

set[IdRole] VARIABLES = {valId(), varId()};

// ============================================================
// Tabla de objetos: se construye antes de recolectar, a partir del arbol completo.
// Guarda, por objeto, sus parametros de tipo (con varianza), sus padres, sus campos
// (parametros del constructor) y sus metodos (definidos con  X.m = method(...)).
// ============================================================
data Miembro
  = campo(str modif, AType tipo)
  | metodo(list[str] nombres, list[AType] params, AType ret)
  | ninguno();

alias Campo   = tuple[str nombre, str modif, AType tipo];
alias InfoObj = tuple[list[str] tps, list[str] varianzas, list[AType] padres,
                      list[Campo] ctor, map[str, Miembro] metodos];

map[str, InfoObj] objetos = ();
set[str] nombresUsuario = {};       // objetos declarados en el programa
set[str] ciclicos = {};             // objetos con herencia ciclica
map[str, loc] primeraDecl = ();     // "X.m" -> primera definicion (para detectar duplicados)

InfoObj infoVacia() = <[], [], [], [], ()>;

// Objeto predefinido: todo objeto tiene  getClass: Class  y  Class tiene  getSimpleName: String
InfoObj infoClass() = <[], [], [], [], ("getSimpleName": metodo([], [], stringType()))>;

// ---------- Recorrido generico del arbol ----------
// Hijos "utiles" de un nodo: se saltan literales y layout y se aplanan las listas,
// opcionales y secuencias (X*, X?, (...)), devolviendo los nodos de sintaxis y lexicos.
bool esIgnorable(Tree t) =
  appl(prod(lit(_), _, _), _) := t || appl(prod(cilit(_), _, _), _) := t
  || appl(prod(layouts(_), _, _), _) := t || char(_) := t;

list[Tree] hijos(Tree t) {
  list[Tree] res = [];
  if (appl(_, list[Tree] hs) := t) {
    for (Tree h <- hs) {
      if (esIgnorable(h)) continue;
      if (appl(regular(_), _) := h) res += hijos(h);
      else res += [h];
    }
  }
  return res;
}

bool esLexico(Tree t) = appl(prod(lex(_), _, _), _) := t || appl(prod(label(_, lex(_)), _, _), _) := t;

void colectar(Tree t, Collector c) {
  for (Tree h <- hijos(t), !esLexico(h)) collect(h, c);
}

// ---------- Tipos escritos por el usuario, calculados sintacticamente ----------
list[Tipo] argumentosDe(Tipo t) = [vt | Atribute at <- hijos(t), Vari v <- hijos(at), Tipo vt <- hijos(v)];

AType tipoSint(Tipo t, set[str] ctx) {
  if (t is tipoInt)    return intType();
  if (t is tipoBool)   return boolType();
  if (t is tipoString) return stringType();
  if (t is tipoChar)   return charType();
  str n = primerIdent(t);
  list[AType] args = [tipoSint(a, ctx) | a <- argumentosDe(t)];
  if (n in ctx && args == []) return typeParamType(n);
  if (n in objetos) return objType(n, args);
  return anyType();   // nombre inexistente: el error lo reporta el `use`
}

alias InfoParam = tuple[str modif, Ident nombre, Tipo tipo];

InfoParam infoParam(Param p) {
  list[Tree] hs = hijos(p);
  str modif = "";
  for (Modificador m <- hs) modif = "<m>";
  return <modif, [i | Ident i <- hs][0], [t | Tipo t <- hs][0]>;
}

list[Param] paramsDe(Tree t) = [p | Params ps <- hijos(t), Param p <- hijos(ps)];

Ident identDe(Tree t) = [n | Ident n <- hijos(t)][0];
str primerIdent(Tree t) = "<identDe(t)>";
str nombreObjeto(Inicializar i) {
  list[Obj] obs = [ob | Obj ob <- hijos(i)];
  return primerIdent(obs[0]);
}

void construirTabla(Tree arbol) {
  list[Inicializar] objs = [i | /Inicializar i := arbol, i is inicializar];
  list[Inicializar] mets = [i | /Inicializar i := arbol, i is memberDef];

  nombresUsuario = {nombreObjeto(i) | i <- objs};
  objetos = ("Class": infoClass()) + (n : infoVacia() | n <- nombresUsuario);
  ciclicos = {};
  primeraDecl = ();

  // 1. parametros de tipo, padres y campos
  for (Inicializar i <- objs) {
    str nm = nombreObjeto(i);
    list[tuple[str, str]] tps = [<v, n> | <v, n> <- tparamsDeObj(i)];
    set[str] ctx = {n | <_, n> <- tps};
    list[AType] padres = [tipoSint(t, ctx) | Extiende e <- hijos(i), Tipo t <- hijos(e)];
    list[Campo] ctor = [];
    for (CtorParams cp <- hijos(i), Param p <- paramsDe(cp)) {
      InfoParam info = infoParam(p);
      ctor += [<"<info.nombre>", info.modif == "var" ? "var" : "val", tipoSint(info.tipo, ctx)>];
    }
    objetos[nm] = <[n | <_, n> <- tps], [v | <v, _> <- tps], padres, ctor, ()>;
  }

  // 2. metodos  X.m = method(...): T
  for (Inicializar i <- mets) {
    str x = primerIdent(i);
    if (x notin objetos) continue;
    Fobject f = [ff | Fobject ff <- hijos(i)][0];
    str m = primerIdent(f);
    str clave = "<x>.<m>";
    if (clave in primeraDecl) continue;
    primeraDecl[clave] = i.src;
    set[str] ctx = toSet(objetos[x].tps);
    list[tuple[str, Ident, Tipo]] ps = [<a, b, c> | Param p <- paramsDe(f), <a, b, c> := infoParam(p)];
    AType ret = tipoSint([t | Tipo t <- hijos(f)][0], ctx);
    objetos[x].metodos[m] = metodo(["<b>" | <_, b, _> <- ps], [tipoSint(c, ctx) | <_, _, c> <- ps], ret);
  }

  // 3. herencia ciclica: se reporta y se cortan los padres para no iterar infinitamente
  for (str n <- nombresUsuario, alcanza(n, n, {})) ciclicos += n;
  for (str n <- ciclicos) objetos[n].padres = [];
}

// Parametros de tipo de un objeto  object X[+A, -B]: [<"+", "A">, <"-", "B">]
list[tuple[str, str]] tparamsDeObj(Inicializar i) =
  [<varianza(v), "<t>"> | Atribute at <- hijos(i), Vari v <- hijos(at), Tipo t <- hijos(v)];

str varianza(Vari v) {
  str s = "<v>";
  return s[0..1] in {"+", "-"} ? s[0..1] : "";
}

bool alcanza(str desde, str objetivo, set[str] vistos) {
  if (desde notin objetos) return false;
  for (objType(p, _) <- objetos[desde].padres) {
    if (p == objetivo) return true;
    if (p notin vistos && alcanza(p, objetivo, vistos + p)) return true;
  }
  return false;
}

// ============================================================
// Subtipado con varianza
// ============================================================
AType subst(AType t, map[str, AType] m) {
  switch (t) {
    case typeParamType(x): return m[x] ? t;
    case objType(n, xs):   return objType(n, [subst(x, m) | x <- xs]);
    case tupleType(xs):    return tupleType([subst(x, m) | x <- xs]);
    case fnType(ps, r):    return fnType([subst(p, m) | p <- ps], subst(r, m));
    default: return t;
  }
}

Miembro subst(Miembro mi, map[str, AType] m) {
  switch (mi) {
    case campo(md, t):        return campo(md, subst(t, m));
    case metodo(ns, ps, r):   return metodo(ns, [subst(p, m) | p <- ps], subst(r, m));
    default: return mi;
  }
}

// Asocia los parametros de tipo de un objeto con sus argumentos (los faltantes valen ?)
map[str, AType] entorno(str n, list[AType] args) {
  if (n notin objetos) return ();
  list[str] tps = objetos[n].tps;
  return (tps[i] : (i < size(args) ? args[i] : anyType()) | i <- index(tps));
}

bool sub(AType l, AType r) = subtipo(l, r, 0);

bool subtipo(AType l, AType r, int prof) {
  if (prof > 100) return false;
  if (l == r) return true;
  if (anyType() := l || anyType() := r) return true;
  if (tupleType(a) := l, tupleType(b) := r)
    return size(a) == size(b) && all(i <- index(a), subtipo(a[i], b[i], prof + 1));
  if (objType(ln, la) := l, objType(rn, ra) := r) {
    if (ln == rn) {
      list[str] vs = ln in objetos ? objetos[ln].varianzas : [];
      for (i <- index(la), i < size(ra)) {
        str v = i < size(vs) ? vs[i] : "";
        bool ok = v == "+" ? subtipo(la[i], ra[i], prof + 1)
                : (v == "-" ? subtipo(ra[i], la[i], prof + 1)
                            : (subtipo(la[i], ra[i], prof + 1) && subtipo(ra[i], la[i], prof + 1)));
        if (!ok) return false;
      }
      return true;
    }
    if (ln in objetos) {
      map[str, AType] env = entorno(ln, la);
      return any(AType p <- objetos[ln].padres, subtipo(subst(p, env), r, prof + 1));
    }
  }
  return false;
}

map[str, AType] unify(AType p, AType a, map[str, AType] m) {
  if (typeParamType(x) := p) {
    if (x notin m) m[x] = a;
    return m;
  }
  if (objType(pn, pxs) := p && objType(an, axs) := a && pn == an) {
    for (i <- index(pxs), i < size(axs)) m = unify(pxs[i], axs[i], m);
  }
  return m;
}

// ============================================================
// Busqueda de campos y metodos (en el objeto y luego en sus padres)
// ============================================================
Miembro buscarEn(str n, list[AType] args, str m, set[str] vistos) {
  if (n in vistos || n notin objetos) return ninguno();
  InfoObj ob = objetos[n];
  map[str, AType] env = entorno(n, args);
  for (Campo f <- ob.ctor, f.nombre == m) return campo(f.modif, subst(f.tipo, env));
  if (m in ob.metodos) return subst(ob.metodos[m], env);
  for (AType p <- ob.padres, objType(pn, pa) := subst(p, env)) {
    Miembro r = buscarEn(pn, pa, m, vistos + n);
    if (!(r is ninguno)) return r;
  }
  return ninguno();
}

Miembro buscarMiembro(AType t, str m) {
  if (objType(n, args) := t) {
    Miembro r = buscarEn(n, args, m, {});
    if (r is ninguno && m == "getClass") return metodo([], [], objType("Class", []));
    return r;
  }
  return ninguno();
}

// ============================================================
// Varianza: +T solo en posiciones covariantes (retornos, campos val),
// -T solo en posiciones contravariantes (parametros de metodos).
// ============================================================
str nombrePos(int pos) = pos == 1 ? "covariante" : (pos == 0 ? "invariante" : "contravariante");

void chequearVarianza(AType t, int pos, map[str, str] vmap, Tree donde, Collector c) {
  switch (t) {
    case typeParamType(x): {
      str v = vmap[x] ? "";
      if (v == "+" && pos != 1)
        c.report(error(donde, "El parámetro covariante +%v no puede aparecer en una posición %v", x, nombrePos(pos)));
      if (v == "-" && pos != -1)
        c.report(error(donde, "El parámetro contravariante -%v no puede aparecer en una posición %v", x, nombrePos(pos)));
    }
    case objType(n, as): {
      list[str] vs = n in objetos ? objetos[n].varianzas : [];
      for (i <- index(as)) {
        str vi = i < size(vs) ? vs[i] : "";
        chequearVarianza(as[i], vi == "+" ? pos : (vi == "-" ? (0 - pos) : 0), vmap, donde, c);
      }
    }
  }
}

// ============================================================
// Punto de entrada
// ============================================================
TModel modeloDesdeArbol(Tree arbol) {
  if (arbol has top) arbol = arbol.top;
  arbol = desambiguar(arbol);
  construirTabla(arbol);
  Collector c = newCollector("collectAndSolve", arbol, getTypePalConfig());
  collect(arbol, c);
  TModel tm = newSolver(arbol, c.run()).run();
  tm.messages += chequearVals(arbol, tm);
  return tm;
}

TypePalConfig getTypePalConfig() = tconfig(isSubType = sub);

// Una variable, parametro o variable de ciclo declarado con val no se puede reasignar.
list[Message] chequearVals(Tree arbol, TModel tm) {
  list[Message] res = [];
  for (/Asig a := arbol, a is asig) {
    Ident n = [x | Ident x <- hijos(a)][0];
    for (loc d <- tm.useDef[n.src], d in tm.definitions, tm.definitions[d].idRole == valId())
      res += [error("No se puede reasignar `<n>`: es un val (inmutable)", n.src)];
  }
  return res;
}

// ============================================================
// Ayudantes de recoleccion
// ============================================================
void mismoTipo(Tree current, Tree hijo, Collector c) {
  c.calculate("tipo", current, [hijo], AType(Solver s) { return s.getType(hijo); });
  collect(hijo, c);
}

void tipoEsperado(Solver s, Tree nodo, AType esperado) {
  if (!sub(s.getType(nodo), esperado))
    s.report(error(nodo, "Se esperaba %t, se encontró %t", esperado, nodo));
}

set[str] contexto(Collector c) = {*x | set[str] x <- c.getStack("tps")};

void requireRetorno(Program cuerpo, Tipo ret, Collector c) {
  c.require("retorno", cuerpo, [cuerpo, ret], void(Solver s) {
    if (!sub(s.getType(cuerpo), s.getType(ret)))
      s.report(error(cuerpo, "El método debe devolver %t, pero su cuerpo devuelve %t", ret, cuerpo));
  });
}

// ============================================================
// Modulo y declaraciones
// ============================================================
void collect(ObjModule current, Collector c)   { colectar(current, c); }
void collect(Declaracion current, Collector c) { colectar(current, c); }

// ============================================================
// Tipos escritos por el usuario
// ============================================================
void collect(Tipo current, Collector c) { collectTipo(current, c, false); }

// crudo = se permite un objeto generico sin argumentos (solo en  new List(...), donde se infieren)
void collectTipo(Tipo t, Collector c, bool crudo) {
  if (t is tipoInt)    { c.fact(t, intType());    return; }
  if (t is tipoBool)   { c.fact(t, boolType());   return; }
  if (t is tipoString) { c.fact(t, stringType()); return; }
  if (t is tipoChar)   { c.fact(t, charType());   return; }

  Ident n = [i | Ident i <- hijos(t)][0];
  str nm = "<n>";
  list[Tipo] args = argumentosDe(t);
  bool tieneArgs = [a | Atribute a <- hijos(t)] != [];
  set[str] ctx = contexto(c);

  if (nm in ctx) {
    if (tieneArgs) c.report(error(t, "El parámetro de tipo %v no recibe argumentos de tipo", nm));
  } else {
    if (nm in nombresUsuario || nm notin objetos) c.use(n, {objectId()});
    if (nm in objetos) {
      int k = size(objetos[nm].tps);
      if (tieneArgs && k == 0)
        c.report(error(t, "%v no es genérico: no recibe argumentos de tipo", nm));
      else if (tieneArgs && size(args) != k)
        c.report(error(t, "%v espera %v argumento(s) de tipo y recibió %v", nm, k, size(args)));
      else if (!tieneArgs && k > 0 && !crudo)
        c.report(error(t, "El objeto genérico %v requiere %v argumento(s) de tipo", nm, k));
    }
  }
  c.fact(t, tipoSint(t, ctx));
  for (Tipo a <- args) collectTipo(a, c, false);
}

// ============================================================
// Objetos, variables y metodos externos
// ============================================================
void collect(Inicializar current, Collector c) {
  if (current is inicializar) colectarObjeto(current, c);
  else if (current is memberDef) colectarMetodoExterno(current, c);
  else colectar(current, c);
}

void colectarObjeto(Inicializar current, Collector c) {
  list[Tree] hs = hijos(current);
  Ident n = [x | Obj ob <- hs, Ident x <- hijos(ob)][0];
  str nombre = "<n>";
  InfoObj info = objetos[nombre];
  map[str, str] vmap = (info.tps[i] : info.varianzas[i] | i <- index(info.tps));

  c.define(nombre, objectId(), n, defType(objType(nombre, [typeParamType(x) | x <- info.tps])));
  if (nombre in ciclicos)
    c.report(error(n, "Herencia cíclica: %v termina extendiéndose a sí mismo", nombre));

  c.enterScope(current);
    c.push("tps", toSet(info.tps));
    for (Extiende e <- hs, Tipo t <- hijos(e)) {
      collectTipo(t, c, false);
      AType pt = tipoSint(t, toSet(info.tps));
      if (!(pt is objType || pt is anyType))
        c.report(error(t, "Solo se puede extender un objeto: %t no es un objeto", pt));
      chequearVarianza(pt, 1, vmap, t, c);
    }
    set[str] vistos = {};
    for (CtorParams cp <- hs, Param p <- paramsDe(cp)) {
      InfoParam info2 = infoParam(p);
      str pn = "<info2.nombre>";
      if (pn in vistos) c.report(error(info2.nombre, "El campo %v está repetido en %v", pn, nombre));
      vistos += pn;
      collect(info2.tipo, c);
      chequearVarianza(tipoSint(info2.tipo, toSet(info.tps)), info2.modif == "var" ? 0 : 1, vmap, info2.tipo, c);
    }
    c.pop("tps");
  c.leaveScope(current);
}

// Cat.talk = method(params): T { cuerpo }
void colectarMetodoExterno(Inicializar current, Collector c) {
  Ident x = [i | Ident i <- hijos(current)][0];
  Fobject f = [ff | Fobject ff <- hijos(current)][0];
  list[Tree] fh = hijos(f);
  Ident m = [i | Ident i <- fh][0];
  Tipo ret = [t | Tipo t <- fh][0];
  str nombre = "<x>";

  c.use(x, {objectId()});
  str clave = "<x>.<m>";
  if (clave in primeraDecl && primeraDecl[clave] != current.src)
    c.report(error(m, "El método %v ya fue definido para %v", "<m>", nombre));

  InfoObj info = (nombre in nombresUsuario) ? objetos[nombre] : infoVacia();
  map[str, str] vmap = (info.tps[i] : info.varianzas[i] | i <- index(info.tps));

  c.enterScope(current);
    c.push("tps", toSet(info.tps));
    // los campos del objeto se pueden usar sin prefijo dentro del metodo
    for (Campo cf <- info.ctor)
      c.define(cf.nombre, cf.modif == "var" ? varId() : valId(), x.src[fragment = "campo-<cf.nombre>"], defType(cf.tipo));
    for (Param p <- paramsDe(f)) {
      collect(p, c);
      Tipo pt = infoParam(p).tipo;
      chequearVarianza(tipoSint(pt, toSet(info.tps)), -1, vmap, pt, c);
    }
    collect(ret, c);
    chequearVarianza(tipoSint(ret, toSet(info.tps)), 1, vmap, ret, c);
    for (Program p <- fh) {
      collect(p, c);
      requireRetorno(p, ret, c);
    }
    c.pop("tps");
  c.leaveScope(current);
}

void collect(Param current, Collector c) {
  InfoParam info = infoParam(current);
  c.define("<info.nombre>", info.modif == "var" ? varId() : valId(), info.nombre, defType(info.tipo));
  collect(info.tipo, c);
}

void collect(Vars current, Collector c) {
  list[Tree] hs = hijos(current);
  Modificador md = [m | Modificador m <- hs][0];
  str modif = "<md>";
  Ident n = [i | Ident i <- hs][0];
  list[Tipo] tipos = [t | Tipo t <- hs];
  Exp e = [x | Exp x <- hs][0];
  IdRole rol = modif == "var" ? varId() : valId();

  if (tipos != []) {
    Tipo t = tipos[0];
    c.define("<n>", rol, n, defType(t));
    c.require("declaracion", current, [e, t], void(Solver s) {
      if (!sub(s.getType(e), s.getType(t)))
        s.report(error(e, "%v se declaró de tipo %t, pero se le asigna %t", "<n>", t, e));
    });
    collect(t, c);
  } else {
    c.define("<n>", rol, n, defType(e));
  }
  collect(e, c);
}

// method nombre(params): T { cuerpo }
void collect(Fnew current, Collector c) {
  list[Tree] hs = hijos(current);
  Ident n = [i | Ident i <- hs][0];
  Program p = [x | Program x <- hs][0];
  list[Firma] firmas = [f | Firma f <- hs];
  list[Param] ps = [*paramsDe(f) | f <- firmas];
  list[Tipo] ptipos = [infoParam(x).tipo | x <- ps];
  list[Tipo] rets = [t | f <- firmas, Tipo t <- hijos(f)];

  c.define("<n>", methodId(), n, defType([*ptipos, *rets], AType(Solver s) {
    return fnType([s.getType(x) | x <- ptipos], rets == [] ? unitType() : s.getType(rets[0]));
  }));

  c.enterScope(current);
    for (Param x <- ps) collect(x, c);
    for (Tipo r <- rets) collect(r, c);
    collect(p, c);
    for (Tipo r <- rets) requireRetorno(p, r, c);
  c.leaveScope(current);
}

// ============================================================
// Programas y sentencias: un bloque vale lo que vale su ultima sentencia
// ============================================================
void collect(Program current, Collector c) {
  list[Sentencia] ss = [x | Sentencia x <- hijos(current)];
  Sentencia ult = ss[-1];
  c.calculate("programa", current, [ult], AType(Solver s) { return s.getType(ult); });
  for (Sentencia x <- ss) collect(x, c);
}

void collect(Sentencia current, Collector c) {
  Tree h = hijos(current)[0];
  if (current is sentExp) c.calculate("sentencia", current, [h], AType(Solver s) { return s.getType(h); });
  else c.fact(current, unitType());
  collect(h, c);
}

void collect(Cuerpo current, Collector c) {
  Tree h = hijos(current)[0];
  if (current is cuerpoAsig) {
    c.fact(current, unitType());
    collect(h, c);
  } else if (current is cuerpoBloque) {
    c.calculate("bloque", current, [h], AType(Solver s) { return s.getType(h); });
    c.enterScope(current);
      collect(h, c);
    c.leaveScope(current);
  } else {
    mismoTipo(current, h, c);
  }
}

// ============================================================
// Instanciacion: new T(args) { overrides }, con inferencia de argumentos de tipo
// ============================================================
void collect(Inst current, Collector c) {
  list[Tree] hs = hijos(current);
  Tipo t = [x | Tipo x <- hs][0];
  list[Exp] es = [e | Args a <- hs, Exp e <- hijos(a)];
  list[Ovri] ovs = [ob | Ovri ob <- hs];
  // new List(...) sin argumentos de tipo: se infieren de los argumentos del constructor
  bool explicito = [a | Atribute a <- hijos(t)] != [];

  c.calculate("new", current, [t, *es], AType(Solver s) {
    AType ty = s.getType(t);
    if (objType(nm, list[AType] explicitos) := ty, nm in nombresUsuario) {
      list[AType] targs = explicito ? explicitos : [];
      InfoObj ob = objetos[nm];
      list[AType] ctor = [f.tipo | f <- ob.ctor];
      if (size(targs) < size(ob.tps)) {
        map[str, AType] m = ();
        for (i <- index(ctor), i < size(es)) m = unify(ctor[i], s.getType(es[i]), m);
        targs = [m[x] ? anyType() | x <- ob.tps];
      }
      map[str, AType] env = entorno(nm, targs);
      if (size(es) != size(ctor))
        s.report(error(current, "El constructor de %v espera %v argumento(s) y recibió %v", nm, size(ctor), size(es)));
      else
        for (i <- index(ctor)) {
          AType esperado = subst(ctor[i], env);
          if (!sub(s.getType(es[i]), esperado))
            s.report(error(es[i], "Se esperaba %t, se encontró %t", esperado, es[i]));
        }
      return objType(nm, targs);
    }
    if (anyType() := ty) return anyType();
    s.report(error(t, "%t no es un objeto que se pueda instanciar", t));
    return anyType();
  });

  collectTipo(t, c, true);
  for (Exp e <- es) collect(e, c);
  for (Ovri ob <- ovs) colectarOverride(ob, current, t, c);
}

// override m(params): T = { cuerpo }  — el metodo debe existir en el objeto instanciado
// (o en sus padres) y la firma debe ser compatible con la original.
void colectarOverride(Ovri ov, Inst inst, Tipo t, Collector c) {
  list[Tree] hs = hijos(ov);
  Ident m = [i | Ident i <- hs][0];
  str nombre = "<m>";
  Program cuerpo = [p | Program p <- hs][0];
  list[Firma] firmas = [f | Firma f <- hs];
  list[Param] ps = [*paramsDe(f) | f <- firmas];
  list[Tipo] ptipos = [infoParam(x).tipo | x <- ps];
  list[Tipo] rets = [r | f <- firmas, Tipo r <- hijos(f)];

  c.enterScope(ov);
    if (firmas != []) {
      for (Param x <- ps) collect(x, c);
      for (Tipo r <- rets) collect(r, c);
    } else if (metodo(ns, pts, _) := buscarMiembro(tipoSint(t, contexto(c)), nombre)) {
      // sin firma: los parametros son los del metodo original
      for (i <- index(ns)) c.define(ns[i], valId(), m.src[fragment = "param-<ns[i]>"], defType(pts[i]));
    }
    collect(cuerpo, c);
  c.leaveScope(ov);

  c.require("override", ov, [inst, cuerpo, *ptipos, *rets], void(Solver s) {
    AType ti = s.getType(inst);
    if (anyType() := ti) return;
    Miembro orig = buscarMiembro(ti, nombre);
    if (!(orig is metodo)) {
      s.report(error(m, "No se puede sobrescribir %v: %t no tiene un método con ese nombre", nombre, ti));
      return;
    }
    AType retDecl = orig.ret;
    if (firmas != []) {
      if (size(ptipos) != size(orig.params))
        s.report(error(m, "El override de %v debe recibir %v parámetro(s) y recibe %v", nombre, size(orig.params), size(ptipos)));
      else
        for (i <- index(ptipos))
          if (!sub(orig.params[i], s.getType(ptipos[i])))
            s.report(error(ptipos[i], "El parámetro del override debe aceptar %t (tipo en el método original) y es %t", orig.params[i], ptipos[i]));
      retDecl = s.getType(rets[0]);
      if (!sub(retDecl, orig.ret))
        s.report(error(rets[0], "El override de %v devuelve %t, que no es subtipo de %t", nombre, retDecl, orig.ret));
    }
    if (!sub(s.getType(cuerpo), retDecl))
      s.report(error(cuerpo, "El cuerpo del override debe devolver %t, pero devuelve %t", retDecl, cuerpo));
  });
}

// ============================================================
// Invocaciones: x, f(a), a.b.c, a.b(x)
// ============================================================
void collect(Inv current, Collector c) {
  list[Tree] hs = hijos(current);
  list[Ident] ids = [x | Ident x <- hs];
  list[Exp] es = [e | Args a <- hs, Exp e <- hijos(a)];
  bool llamada = current is invCall;
  Ident first = ids[0];

  if (size(ids) == 1 && !llamada) {
    c.use(first, VARIABLES);
    c.calculate("ref", current, [first], AType(Solver s) { return s.getType(first); });
  } else if (size(ids) == 1) {
    c.use(first, {methodId()});
    c.calculate("llamada", current, [first, *es], AType(Solver s) {
      AType f = s.getType(first);
      if (fnType(ps, r) := f) {
        if (size(ps) != size(es))
          s.report(error(current, "%v espera %v argumento(s) y recibió %v", "<first>", size(ps), size(es)));
        else
          for (i <- index(ps), !sub(s.getType(es[i]), ps[i]))
            s.report(error(es[i], "Se esperaba %t, se encontró %t", ps[i], es[i]));
        return r;
      }
      return anyType();
    });
  } else {
    // acceso a campos y metodos: cada segmento se busca en el tipo del anterior
    c.use(first, VARIABLES);
    c.calculate("acceso", current, [first, *es], AType(Solver s) {
      AType t = s.getType(first);
      for (i <- [1 .. size(ids)]) {
        str m = "<ids[i]>";
        bool ultimo = i == size(ids) - 1;
        if (anyType() := t) return anyType();
        if (!(t is objType)) {
          s.report(error(ids[i], "%t no tiene campos ni métodos: no existe %v", t, m));
          return anyType();
        }
        Miembro mi = buscarMiembro(t, m);
        switch (mi) {
          case ninguno(): {
            s.report(error(ids[i], "%t no tiene un campo ni un método llamado %v", t, m));
            return anyType();
          }
          case campo(_, ft): {
            if (ultimo && llamada) {
              s.report(error(ids[i], "%v es un campo de %t, no un método", m, t));
              return anyType();
            }
            t = ft;
          }
          case metodo(_, ps, r): {
            list[Exp] reales = (ultimo && llamada) ? es : [];
            if (size(ps) != size(reales))
              s.report(error(ids[i], "El método %v de %t espera %v argumento(s) y recibió %v", m, t, size(ps), size(reales)));
            else
              for (j <- index(ps), !sub(s.getType(reales[j]), ps[j]))
                s.report(error(reales[j], "Se esperaba %t, se encontró %t", ps[j], reales[j]));
            t = r;
          }
        }
      }
      return t;
    });
  }
  for (Exp e <- es) collect(e, c);
}

// ============================================================
// Asignaciones:  x = e   y   obj.campo = e
// ============================================================
void collect(Asig current, Collector c) {
  list[Tree] hs = hijos(current);
  list[Ident] ids = [x | Ident x <- hs];
  Exp e = [x | Exp x <- hs][0];

  if (current is asig) {
    Ident n = ids[0];
    c.use(n, VARIABLES);
    c.require("asignacion", current, [n, e], void(Solver s) {
      if (!sub(s.getType(e), s.getType(n)))
        s.report(error(e, "No se puede asignar %t a %v, que es de tipo %t", e, "<n>", n));
    });
  } else {
    Ident ob = ids[0];
    Ident f = ids[1];
    c.use(ob, VARIABLES);
    c.require("asignacion de campo", current, [ob, e], void(Solver s) {
      AType t = s.getType(ob);
      if (anyType() := t) return;
      switch (buscarMiembro(t, "<f>")) {
        case campo(md, ft): {
          if (md != "var")
            s.report(error(f, "El campo %v de %t es val: no se puede reasignar", "<f>", t));
          if (!sub(s.getType(e), ft))
            s.report(error(e, "No se puede asignar %t al campo %v, que es de tipo %t", e, "<f>", ft));
        }
        case metodo(_, _, _):
          s.report(error(f, "%v es un método de %t, no un campo", "<f>", t));
        default:
          s.report(error(f, "%t no tiene un campo llamado %v", t, "<f>"));
      }
    });
  }
  collect(e, c);
}

// ============================================================
// Literales, envoltorios y strings
// ============================================================
void collect(current: (ExpAtom)`<Num _>`,  Collector c) { c.fact(current, intType()); }
void collect(current: (ExpAtom)`<Bool _>`, Collector c) { c.fact(current, boolType()); }
void collect(current: (ExpAtom)`<Char _>`, Collector c) { c.fact(current, charType()); }
void collect(current: (ExpAtom)`<String k>`, Collector c) { mismoTipo(current, k, c); }

void collect(String current, Collector c) {
  c.fact(current, stringType());
  for (StringPart sp <- hijos(current), Pstr p <- hijos(sp)) collect(p, c);
}

void collect(Pstr current, Collector c) {
  if (current is interpolatedIdent) {
    c.use([i | Ident i <- hijos(current)][0], VARIABLES);
  } else {
    for (Exp e <- hijos(current)) collect(e, c);
  }
}

void collect(current: (Exp)`<ExpAtom a>`,         Collector c) { mismoTipo(current, a, c); }
void collect(current: (ExpAtom)`( <Exp e> )`,     Collector c) { mismoTipo(current, e, c); }
void collect(current: (ExpAtom)`<Inv i>`,         Collector c) { mismoTipo(current, i, c); }
void collect(current: (ExpAtom)`<Inst i>`,        Collector c) { mismoTipo(current, i, c); }
void collect(current: (ExpAtom)`<Cond k>`,        Collector c) { mismoTipo(current, k, c); }
void collect(current: (ExpAtom)`<Impri p>`,       Collector c) { mismoTipo(current, p, c); }

// print/println valen lo mismo que su argumento
void collect(current: (Impri)`<PrintKind _> ( <Exp e> )`, Collector c) { mismoTipo(current, e, c); }

void collect(current: (ExpAtom)`<Tuple t>`, Collector c) {
  list[Ident] ids = [x | Ident x <- hijos(t)];
  for (Ident x <- ids) c.use(x, VARIABLES);
  c.calculate("tupla", current, ids, AType(Solver s) { return tupleType([s.getType(x) | x <- ids]); });
}

void collect(current: (Rango)`<ExpAtom a> to <ExpAtom b>`, Collector c) {
  c.calculate("rango", current, [a, b], AType(Solver s) {
    tipoEsperado(s, a, intType());
    tipoEsperado(s, b, intType());
    return rangeType();
  });
  collect(a, b, c);
}

// ============================================================
// Operadores
// ============================================================
void binario(Exp current, Exp l, Exp r, AType operando, AType resultado, Collector c) {
  c.calculate("operador", current, [l, r], AType(Solver s) {
    tipoEsperado(s, l, operando);
    tipoEsperado(s, r, operando);
    return resultado;
  });
  collect(l, r, c);
}

void comparable(Exp current, Exp l, Exp r, Collector c) {
  c.calculate("comparacion", current, [l, r], AType(Solver s) {
    if (!(sub(s.getType(l), s.getType(r)) || sub(s.getType(r), s.getType(l))))
      s.report(error(current, "No se pueden comparar %t y %t", l, r));
    return boolType();
  });
  collect(l, r, c);
}

void collect(current: (Exp)`<Exp l> + <Exp r>`,  Collector c) { binario(current, l, r, intType(), intType(), c); }
void collect(current: (Exp)`<Exp l> - <Exp r>`,  Collector c) { binario(current, l, r, intType(), intType(), c); }
void collect(current: (Exp)`<Exp l> * <Exp r>`,  Collector c) { binario(current, l, r, intType(), intType(), c); }
void collect(current: (Exp)`<Exp l> / <Exp r>`,  Collector c) { binario(current, l, r, intType(), intType(), c); }
void collect(current: (Exp)`<Exp l> % <Exp r>`,  Collector c) { binario(current, l, r, intType(), intType(), c); }
void collect(current: (Exp)`<Exp l> ** <Exp r>`, Collector c) { binario(current, l, r, intType(), intType(), c); }

void collect(current: (Exp)`<Exp l> \< <Exp r>`,  Collector c) { binario(current, l, r, intType(), boolType(), c); }
void collect(current: (Exp)`<Exp l> \> <Exp r>`,  Collector c) { binario(current, l, r, intType(), boolType(), c); }
void collect(current: (Exp)`<Exp l> \<= <Exp r>`, Collector c) { binario(current, l, r, intType(), boolType(), c); }
void collect(current: (Exp)`<Exp l> \>= <Exp r>`, Collector c) { binario(current, l, r, intType(), boolType(), c); }

void collect(current: (Exp)`<Exp l> = <Exp r>`,    Collector c) { comparable(current, l, r, c); }
void collect(current: (Exp)`<Exp l> \<\> <Exp r>`, Collector c) { comparable(current, l, r, c); }

void collect(current: (Exp)`<Exp l> in <Exp r>`, Collector c) { c.fact(current, boolType()); collect(l, r, c); }
void collect(current: (Exp)`<Exp l> in <Rango r>`, Collector c) {
  c.calculate("in", current, [l, r], AType(Solver s) { tipoEsperado(s, l, intType()); return boolType(); });
  collect(l, r, c);
}

void collect(current: (Exp)`<Exp l> and <Exp r>`,  Collector c) { binario(current, l, r, boolType(), boolType(), c); }
void collect(current: (Exp)`<Exp l> or <Exp r>`,   Collector c) { binario(current, l, r, boolType(), boolType(), c); }
void collect(current: (Exp)`<Exp l> =\> <Exp r>`,  Collector c) { binario(current, l, r, boolType(), boolType(), c); }

void collect(current: (Exp)`neg <Exp e>`, Collector c) {
  c.calculate("neg", current, [e], AType(Solver s) { tipoEsperado(s, e, boolType()); return boolType(); });
  collect(e, c);
}

// ============================================================
// if y ciclos
// ============================================================
void collect(current: (Cond)`if <Exp g> then <Cuerpo a> else <Cuerpo b>`, Collector c) {
  c.calculate("if", current, [g, a, b], AType(Solver s) {
    tipoEsperado(s, g, boolType());
    AType ta = s.getType(a);
    AType tb = s.getType(b);
    if (sub(tb, ta)) return ta;
    if (sub(ta, tb)) return tb;
    s.report(error(current, "Las ramas tienen tipos incompatibles: %t y %t", a, b));
    return anyType();
  });
  collect(g, a, b, c);
}

// La variable de un ciclo sobre un rango es Int; sobre otra fuente no se conoce su tipo.
// En ambos casos es inmutable (val).
void collect(Loop current, Collector c) {
  list[Tree] hs = hijos(current);
  Cuerpo b = [x | Cuerpo x <- hs][0];
  c.enterScope(current);
    if (current is loopIn) {
      LoopVariable v = [x | LoopVariable x <- hs][0];
      LoopSource src = [x | LoopSource x <- hs][0];
      AType tv = (src is loopRange && v is loopIdent) ? intType() : anyType();
      for (/Ident x := v) c.define("<x>", valId(), x, defType(tv));
      collect(hijos(src)[0], c);
    } else {
      Inv i = [x | Inv x <- hs][0];
      for (Tuple t <- hs, /Ident x := t) c.define("<x>", valId(), x, defType(anyType()));
      collect(i, c);
    }
    collect(b, c);
  c.leaveScope(current);
}
