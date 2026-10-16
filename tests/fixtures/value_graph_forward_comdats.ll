@a = global i8 1, comdat($later)
define void @f() comdat($later) {
entry:
  ret void
}
@"\80" = global i8 2, comdat
@explicit = global i8 3, comdat($"\FF")
define void @"\81"() comdat { ret void }
$"\FF" = comdat largest
$later = comdat any
$"\80" = comdat exactmatch
$"\81" = comdat samesize
