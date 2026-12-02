object Animal(val name: String)
object Dog(val name: String, var age: Int) extends Animal
Animal.speak = method(times: Int): String { name }
method main {
  val d = new Dog("rex", 3)
  val n: String = d.name
  val a: Int = d.age
  val s: String = d.speak(2)
  val w: Int = d.speak(2)
  d.speak("x")
  d.fly()
  val z = d.color
  d.age = 4
  d.name = "x"
  d.age = "x"
  val k: String = d.getClass.getSimpleName
  val q = 3
  val r = q.foo
}
