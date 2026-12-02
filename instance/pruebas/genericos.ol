object Animal
object Dog extends Animal
object List[+A](val item: A)
object Box[T](var content: T)
List.add = method(x: A): List[A]
object Sink[-B](val last: B)
method main {
  val a: List[Dog, Dog] = new List(new Dog)
  val b: Dog[Int] = new Dog
  val c: List = new List(new Dog)
  val d: List[Animal] = new List(new Dog)
  val e: Box[Animal] = new Box[Dog](new Dog)
  val f: List[Int] = new List("x")
  val g: Box[Dog] = new Box(new Dog)
}
