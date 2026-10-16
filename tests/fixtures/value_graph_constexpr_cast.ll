@number = global i32 7
@other = global i32 9
@address = global i64 ptrtoint (ptr @number to i64)
@pointer = global ptr inttoptr (i64 4096 to ptr)
@small = global i32 trunc (i64 ptrtoint (ptr @number to i64) to i32)
@space = global ptr addrspacecast (ptr addrspace(1) null to ptr)
