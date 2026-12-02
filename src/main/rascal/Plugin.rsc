module Plugin

import IO;
import ParseTree;
import util::Reflective;
import util::IDEServices;
import util::LanguageServer;
import Relation;
import Message;

import Syntax;
import Checker;

PathConfig pcfg = getProjectPathConfig(|project://rascaldsl|);
Language objLang = language(pcfg, "Objectilang", {"ol"}, "Plugin", "contribs");

// parsing: se permite la ambiguedad "x = e" (asignacion/igualdad), que modeloDesdeArbol resuelve.
// analysis: corre el chequeador de tipos y muestra sus mensajes en el editor.
set[LanguageService] contribs() = {
    parsing(parser(#start[ObjModule], allowAmbiguity=true)),
    analysis(Summary (loc origen, Tree t) {
        return summary(origen, messages = {<m.at, m> | Message m <- modeloDesdeArbol(t).messages});
    })
};

void main() {
    registerLanguage(objLang);
}
