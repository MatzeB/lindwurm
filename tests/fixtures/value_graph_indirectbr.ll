define void @computed(ptr %address) {
entry:
  indirectbr ptr %address, [label %zero, label %one]
zero:
  ret void
one:
  ret void
}
define void @empty(ptr %address) {
entry:
  indirectbr ptr %address, []
}
