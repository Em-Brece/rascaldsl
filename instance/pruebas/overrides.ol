object Food
object DogFood extends Food
object Animal
object Feeder[-In, +Out]
Feeder.feed = method(x: In): Out
method main {
  val f1: Feeder[Animal, Food] = new Feeder[Animal, Food] {
    override feed(a: Animal): DogFood = { new DogFood }
  }
  val f2 = new Feeder[Animal, Food] {
    override eat(a: Animal): Food = { new Food }
  }
  val f3 = new Feeder[Animal, Food] {
    override feed(a: Animal, b: Animal): Food = { new Food }
  }
  val f4 = new Feeder[Animal, DogFood] {
    override feed(a: Animal): Food = { new Food }
  }
  val f5 = new Feeder[Animal, Food] {
    override feed(a: Animal): Food = { 3 }
  }
  val f6 = new Feeder[Animal, Food] {
    override feed = { val y: Animal = x
      new Food }
  }
  val f7 = new Feeder[Animal, Food] {
    override feed(a: DogFood): Food = { new Food }
  }
}
