method doble(n: Int, var m: Int): Int {
  m = n * 2
  n = 3
  m
}
method main {
  for (i <- 1 to 3) i = 5
  val s: String = print("hola")
  println(doble(2, 3))
}
