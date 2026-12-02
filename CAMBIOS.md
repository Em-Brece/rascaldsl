# Cómo ejecutar el proyecto en VS Code

## 1. Generar el código de un ejemplo (ejecución del lenguaje)

En la terminal de Rascal, importar el generador y pasarle la ubicación de un `.ol`:

```
import Generator;
generar(|project://rascaldsl/instance/snippet1.ol|);
```

Se repite cambiando el número para `snippet2`, `snippet3` y `snippet4`. No hay que "cargar"
el ejemplo aparte: la función lee el archivo, construye el AST y muestra el código generado.


Para generar los cuatro ejemplos de una vez existe un punto de entrada en `Main`:

```
import Main;
main([]);
```

## 3. Chequear los tipos de un ejemplo

En la misma terminal se importa el chequeador y se inspeccionan los mensajes:

```
import Checker;
import Parser;
modeloDesdeArbol(parsear(|project://rascaldsl/instance/snippet1.ol|)).messages;
```

---

# Proyecto 2 – Objectilang: cambios a la gramática del Proyecto 1

**Integrantes:** Daniel Tinjaca y Santiago Ortega

**Declaración de origen:** partimos de nuestra propia solución del Proyecto 1. No utilizamos la solución de otro grupo.

## 1. Criterio general

Conservamos la estructura y los nombres de los no terminales del documento del Proyecto 1. Los nombres son los mismos con la inicial en mayúscula, que Rascal exige para los no terminales (tipo → Tipo, inicializar → Inicializar). La única excepción es module, que es palabra reservada de Rascal y pasa a llamarse ObjModule.

## 2. No terminales que se agregaron o cambiaron

| Elemento | Proyecto 1 (Word) | Proyecto 2 (Rascal) | Por qué |
|---|---|---|---|
| Símbolo inicial | module | ObjModule | module es palabra reservada de Rascal. |
| inst | "new"? tipo (...) | "new" Tipo Args? Ovrs? (new obligatorio) | Sin new, Foo(1) se podía leer como instancia y como invocación (Tipo e Inv empiezan igual): ambigüedad. |
| cond | ("else" cuerpo)? | else obligatorio | Con else opcional, if a then if b then x else y tiene dos lecturas (else colgante). |
| rango | num "to" num | RangeBound "to" RangeBound, donde el límite es Num o Inv | Ampliación: los límites pueden ser una invocación (por ejemplo una variable), no solo un número. |
| Argumentos de inst | ("(" exp ("," exp)* ")")? (al menos un argumento) | Args = "(" {Exp ","}* ")" | Se reutiliza la misma pieza que en inv, por lo que new Foo() también se acepta. |
| ident | letter (letter \| digit \| "_")* | Igual, pero sin las palabras reservadas (keyword Reserved) | Evita que if o object se lean como identificador. |
| Palabras clave y operadores de palabra (and, or, in, neg, val, var, print, println, true, false) | Sin restricción | Terminan donde no siga letra, dígito o _ (!>>) | Evita que index se lea como in + dex. |
| Espacios y comentarios | No se definían | layout: espacios, tabs, saltos de línea y comentarios // | Rascal necesita saber qué separa los símbolos entre sí. |
| Sentencia que empieza con ( | program admitía cualquier exp como sentencia | ExpSent = ExpHead ExpTail*, y ExpHead no incluye tuple ni "(" exp ")" | Una sentencia que empezara con ( se confundía con una llamada de la sentencia anterior (ambigüedad). |

## 3. Decisiones de diseño

- ; y \n no son terminales: las sentencias no llevan separador.
- Una sentencia no puede empezar con (, para evitar la ambigüedad con una llamada.
- else es obligatorio en Cond.
- nop (+ / -) sigue reutilizado para el signo, la aritmética y la varianza de los genéricos, como en el Proyecto 1.

## 4. Decisiones del AST

- Las partes opcionales se representan como list[...] con 0 o 1 elemento.
- Los identificadores, números, booleanos y operadores se guardan como str.
- El texto de los strings se guarda tal cual aparece en el programa, con sus comillas; los operadores se guardan como texto (por ejemplo ">").
- Los nombres de los constructores del AST coinciden con las etiquetas de Syntax.rsc, que es lo que permite a implode emparejarlos automáticamente.

---

# Proyecto 3

## 1. Preparar la gramática para que el lenguaje funcione

Antes de poder ejecutar o tipar, se corrigió la gramática para que aceptara exactamente el
lenguaje del enunciado y sin ambigüedades:

- Se ajustaron los operadores al conjunto real del Proyecto 1 (la igualdad es `=`, se
  agregó `=>`) y `neg` pasó a ser un operador de prefijo general.
- Las cadenas y su interpolación (`$ident`, `${exp}`) se ajustaron al alfabeto del lenguaje.
- Se eliminaron las ambigüedades restantes separando producciones que empezaban igual
  (instancia vs. invocación, llamada vs. referencia, tupla vs. paréntesis). La gramática se
  verificó sin ambigüedades sobre los cuatro ejemplos, tanto al parsear como al construir el
  AST con `implode`.

## 2. Ejecución mediante generación de código

- Se definió una familia de funciones `generate(...)` sobrecargadas, una por tipo de nodo,
  que recorren el AST y producen el texto correspondiente. Rascal elige la variante por el
  tipo del nodo, igual que en el ejemplo del tutorial.
- Para unir las partes se usaron únicamente operaciones del vocabulario del tutorial
  (concatenación e `intercalate`), evitando utilidades ajenas a él.
- `Main` expone un punto de entrada que genera y muestra en consola los cuatro ejemplos,
  conservando solo lo necesario para ejecutarlos.

## 3. Tipos y chequeo con TypePal

El chequeo de tipos se delega a **TypePal**. Se instaló la versión compatible con la versión
de Rascal del proyecto y se declaró como dependencia. Sobre ella se definió:

- **Tipos básicos del lenguaje** (Int, Bool, String y Char) y los tipos de objeto, que
  llevan sus parámetros genéricos. Char se incorporó en esta fase porque el lenguaje lo
  requiere a nivel de literales.
- **Reglas de recolección** (`collect`/`define`/`use`) que registran dónde se declara cada
  nombre y dónde se usa, y **reglas de tipo** para expresiones, operadores, condicionales,
  declaraciones y asignaciones, comprobando que los tipos encajen con lo declarado.
- **Genéricos con varianza.** El subtipado respeta los modificadores `+` (covarianza) y `-`
  (contravarianza) de los parámetros de tipo, tal como se describe en el enunciado, además
  de inferir los argumentos de tipo al instanciar (`new`).

## 5. "Lo que se usa debe existir"

Como regla de validación adicional, toda referencia a una variable, objeto, método o
parámetro de tipo debe estar declarada previamente. Si no lo está, el chequeador reporta un
error de elemento indefinido. Esta regla cae de forma natural de las reglas `use` de TypePal.

## 6. Decisiones

- Los nombres de los constructores del AST coinciden con las etiquetas de `Syntax.rsc`, lo
  que permite a `implode` emparejarlos automáticamente, y una pasada de desambiguación
  resuelve los casos límite (por ejemplo, asignación frente a igualdad) antes del chequeo.
- El propio enunciado del Proyecto 1 escribe el Snippet 3 de forma inconsistente (define
  `object Transformer` pero luego `Transform.transform`); en los ejemplos se usó el nombre
  coherente `Transformer`.

## 7. Correcciones a la revisión del Proyecto 3

| Comentario | Corrección |
|---|---|
| Faltan palabras reservadas | Se agregaron `to` y los tipos básicos `Int`, `Bool`, `String`, `Char`. Los tipos básicos son ahora producciones propias de `Tipo` (`tipoInt`, `tipoBool`, `tipoString`, `tipoChar`), así que `object Int` o `val to = 3` son errores de sintaxis. |
| Las asignaciones no se derivan correctamente | El cuerpo de `for` y de las ramas de `if` acepta asignaciones (`cuerpoAsig`); antes `for (i <- 1 to 3) x = x + i` se leía como una igualdad. Una sentencia-expresión no puede tener la igualdad como raíz (`Exp!expEq`), y los casos que siguen ambiguos (`x = a and b`) se resuelven a favor de la asignación. Se agregó la asignación de campos `obj.campo = e`. El plugin parsea permitiendo esa ambigüedad (antes marcaba error en cualquier `x = 3`). |
| Los accesos a métodos no están bien tipados | `a.b`, `a.b(x)` y `a.b.c` se tipan buscando el miembro en el tipo del segmento anterior (en el objeto y luego en sus padres), sustituyendo los argumentos genéricos. Se verifican número y tipos de los argumentos. Todo objeto tiene el método predefinido `getClass`, que devuelve `Class` (con `getSimpleName: String`). |
| No existe verificación de tipos para val ni var | `val x: T = e` y `var x: T = e` exigen `e <: T`. Reasignar un `val` (también parámetros sin modificador y variables de ciclo) es error, igual que asignar a un campo `val`. |
| No existe verificación de tipos para generics | Se verifica el número de argumentos de tipo (`List[Dog, Dog]`), que no se den argumentos a un objeto no genérico (`Dog[Int]`), que un genérico no se use sin argumentos en una anotación (`val x: List`), y la varianza: `+T` solo en posiciones covariantes (retornos, campos `val`) y `-T` solo en contravariantes (parámetros). Los métodos externos (`Transformer.transform = method(input: In): Out`) ven los parámetros de tipo de su objeto: se eliminó la limitación conocida de la entrega anterior. |
| No se verifica la existencia de campos ni métodos | Acceder a un campo o método inexistente, llamar a un campo o acceder a miembros de un tipo básico es error. Dentro de un método externo los campos del objeto se usan sin prefijo. |
| No se verifican métodos sobrescritos con override | El método debe existir en el objeto instanciado o en sus padres; con firma, debe tener los mismos parámetros (cada uno debe aceptar el tipo original) y un retorno subtipo del original; el cuerpo debe devolver el tipo declarado. Sin firma, el override usa los parámetros del método original. |
| No se detectan algunos elementos inexistentes | Además de lo anterior: `extends` de algo que no es un objeto, herencia cíclica, métodos externos repetidos, campos repetidos en el constructor, y el cuerpo de un método que no devuelve su tipo declarado (`print`/`println` valen lo mismo que su argumento). |

El chequeador construye antes de recolectar una tabla con los objetos del programa (parámetros
de tipo y varianza, padres, campos y métodos), que usan el subtipado, la búsqueda de miembros y
los overrides.

## 8. Pruebas

`instance/pruebas/` tiene un programa por comentario con los errores que debe reportar, y
`Pruebas.rsc` los verifica junto con los cuatro snippets:

```
import Pruebas;
main([]);
```

Resultado actual: 16/16 pruebas correctas (snippets 1–3 sin errores; el Snippet 4 solo reporta
`a`, `b` y `ratings`, que no están definidos en el fragmento del enunciado).

---

# Proyecto 4 – Ejecutar Objectilang desde Kotlin

Se reutiliza la definición del Proyecto 3 (con las correcciones de la revisión) y se ejecuta desde
una aplicación de escritorio en Kotlin (Compose), basada en el esqueleto entregado con el enunciado.

## 1. Flujo

```
[GUI Kotlin: el usuario elige un .ol y pulsa "Correr"]
        ↓
[ObjectilangService.kt] lanza Rascal como subproceso:
   java -cp rascal.jar;typepal.jar org.rascalmpl.shell.RascalShell RunnerJson <archivo.ol> <salida.json>
        ↓
[RunnerJson.rsc] parsea → desambigua → chequea tipos (TypePal) → construye el AST (implode)
                 → exporta el AST y la información del archivo a <salida.json>
        ↓
[ObjectilangService.kt] abre <salida.json> y lo convierte en RunResult
        ↓
[MainWindow.kt] muestra el resultado
```

## 2. Lado Rascal

- **`Exportar.rsc`**: convierte el AST a JSON (`asJSON` de `lang::json::IO`, con el nombre de cada
  constructor y sin ubicaciones), arma la lista de módulos del archivo y las estadísticas.
- **`RunnerJson.rsc`**: punto de entrada. Recibe el archivo y la ruta del JSON de salida; siempre
  escribe un único objeto JSON, también cuando falla el parser (con línea, columna, la línea del
  programa y el `ParseError` original de Rascal).

Se consideran **módulos** las declaraciones de primer nivel de un programa Objectilang: objetos
(con sus parámetros de tipo, padre, campos y métodos), métodos (`method main`), métodos de objeto
(`Cat.talk = method ...`) y variables globales.

## 3. Lado Kotlin (`kotlin-app/`)

El paquete del esqueleto (`milang`) se renombró a `objectilang`.

- **`service/ObjectilangService.kt`** (el `VeriLangService.kt` del enunciado): lanza Rascal, lee el
  archivo JSON y lo deserializa. A diferencia del esqueleto (que usa `rascal-shell-stable.jar`), el
  proyecto usa Maven: los jars de Rascal 0.43.0 y TypePal 0.17.4 se toman de `~/.m2` (se descargan
  con `mvn compile`) y Rascal se ejecuta desde la raíz del proyecto, donde lee `pom.xml`. Se pueden
  indicar otros jars con `RASCAL_JAR` y `TYPEPAL_JAR`.
- **`model/RunResult.kt`**: el JSON de `RunnerJson.rsc`, ampliado con `parseError`, `modules`,
  `estadisticas` y `ast`.
- **`ui/MainWindow.kt`**: muestra
  - el estado del **parser** (OK / FAIL); en un archivo incorrecto, el error de sintaxis señalado en
    la línea y el error original de Rascal,
  - la **lista de módulos** del archivo (tipo, nombre, línea, firma y detalles),
  - el resultado del chequeo de **tipos** y de **existencia** de elementos (Proyecto 3), con sus errores,
  - **estadísticas** del AST (objetos, métodos, overrides, sentencias, instanciaciones, ambigüedades resueltas),
  - el **código generado** y el **AST exportado** en JSON (desplegable).

## 4. Cómo ejecutar

Requisitos: JDK 17 o superior y haber ejecutado `mvn compile` una vez en la raíz (descarga Rascal y
TypePal). No hace falta instalar Gradle: el proyecto incluye el wrapper.

```
cd kotlin-app
gradlew run                                           # interfaz gráfica
gradlew run --args="--abrir ../instance/snippet1.ol"  # interfaz con un archivo ya ejecutado
gradlew run --args="--cli ../instance/snippet3.ol"    # resultado en la consola
```

En macOS/Linux se usa `./gradlew`. La primera ejecución descarga Compose (unos minutos); cada
archivo tarda unos 10 segundos, que es lo que tarda Rascal en cargar el lenguaje.
