method main {
  var x: Int = 0
  var ok: Bool = true
  for (i <- 1 to 3) x = x + i
  x = x * 2
  ok = x > 1 and true
  val iguales: Bool = x = 12
  if x > 3 then { x = 1 } else { x = 2 }
}
