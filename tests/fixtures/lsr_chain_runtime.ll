
@checksum = global i64 0
@buffer = global [1024 x i8] zeroinitializer
define void @consume(i32 %a,i32 %b) {
entry:
 %x=sext i32 %a to i64
 %y=sext i32 %b to i64
 call void @consume64(i64 %x,i64 %y)
 ret void
}
define void @consume16(i16 %a) {
entry:
 %x=sext i16 %a to i64
 call void @consume64(i64 %x,i64 0)
 ret void
}
define void @consume_ptr(ptr %a,ptr %b) {
entry:
 %x=ptrtoint ptr %a to i64
 %y=ptrtoint ptr %b to i64
 call void @consume64(i64 %x,i64 %y)
 ret void
}
define void @consume64(i64 %a,i64 %b) {
entry:
 %old=load i64,ptr @checksum
 %mix=mul i64 %old,37
 %x=add i64 %mix,%a
 %y=add i64 %x,%b
 store i64 %y,ptr @checksum
 ret void
}
