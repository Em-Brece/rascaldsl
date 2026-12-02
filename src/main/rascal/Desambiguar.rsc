module Desambiguar

import ParseTree;
import List;
import Set;

int numTextos(Tree t) = size([x | /x:appl(prod(label("stringText", _), _, _), _) := t]);

// "x = e" en posicion de sentencia (o de cuerpo de if/for) es una asignacion, no una igualdad.
Tree escoger(set[Tree] alts) {
  for (a <- alts, appl(prod(label(etiqueta, _), _, _), _) := a, etiqueta in {"sentAsig", "cuerpoAsig"}) return a;
  list[Tree] l = toList(alts);
  return sort(l, bool(Tree a, Tree b) { return numTextos(a) > numTextos(b); })[0];
}

Tree desambiguar(Tree t) = bottom-up visit(t) {
  case amb(set[Tree] alts) => escoger(alts)
};
