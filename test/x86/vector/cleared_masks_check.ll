; Runs each function of cleared_masks.ll against llc's code for it, @o_*, on lanes
; of several signs, and returns the number of those that differ.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@n0 = private constant [19 x i8] c"class4_half_select\00"
@n1 = private constant [19 x i8] c"class4_half_masked\00"
@n2 = private constant [19 x i8] c"class4_most_select\00"
@n3 = private constant [19 x i8] c"class4_most_masked\00"
@n4 = private constant [21 x i8] c"class4_signed_select\00"
@n5 = private constant [21 x i8] c"class4_signed_masked\00"
@n6 = private constant [18 x i8] c"class4_and_select\00"
@n7 = private constant [18 x i8] c"class4_and_masked\00"
@n8 = private constant [20 x i8] c"class4_holes_select\00"
@n9 = private constant [20 x i8] c"class4_holes_masked\00"
@n10 = private constant [19 x i8] c"class4_down_select\00"
@n11 = private constant [19 x i8] c"class4_down_masked\00"
@n12 = private constant [17 x i8] c"class4_up_select\00"
@n13 = private constant [17 x i8] c"class4_up_masked\00"
@n14 = private constant [19 x i8] c"class4_wide_select\00"
@n15 = private constant [19 x i8] c"class4_wide_masked\00"
@n16 = private constant [21 x i8] c"compare4_half_select\00"
@n17 = private constant [21 x i8] c"compare4_half_masked\00"
@n18 = private constant [21 x i8] c"compare4_most_select\00"
@n19 = private constant [21 x i8] c"compare4_most_masked\00"
@n20 = private constant [23 x i8] c"compare4_signed_select\00"
@n21 = private constant [23 x i8] c"compare4_signed_masked\00"
@n22 = private constant [20 x i8] c"compare4_and_select\00"
@n23 = private constant [20 x i8] c"compare4_and_masked\00"
@n24 = private constant [22 x i8] c"compare4_holes_select\00"
@n25 = private constant [22 x i8] c"compare4_holes_masked\00"
@n26 = private constant [21 x i8] c"compare4_down_select\00"
@n27 = private constant [21 x i8] c"compare4_down_masked\00"
@n28 = private constant [19 x i8] c"compare4_up_select\00"
@n29 = private constant [19 x i8] c"compare4_up_masked\00"
@n30 = private constant [21 x i8] c"compare4_wide_select\00"
@n31 = private constant [21 x i8] c"compare4_wide_masked\00"
@n32 = private constant [19 x i8] c"class8_half_select\00"
@n33 = private constant [19 x i8] c"class8_half_masked\00"
@n34 = private constant [19 x i8] c"class8_most_select\00"
@n35 = private constant [19 x i8] c"class8_most_masked\00"
@n36 = private constant [21 x i8] c"class8_signed_select\00"
@n37 = private constant [21 x i8] c"class8_signed_masked\00"
@n38 = private constant [18 x i8] c"class8_and_select\00"
@n39 = private constant [18 x i8] c"class8_and_masked\00"
@n40 = private constant [20 x i8] c"class8_holes_select\00"
@n41 = private constant [20 x i8] c"class8_holes_masked\00"
@n42 = private constant [19 x i8] c"class8_down_select\00"
@n43 = private constant [19 x i8] c"class8_down_masked\00"
@n44 = private constant [17 x i8] c"class8_up_select\00"
@n45 = private constant [17 x i8] c"class8_up_masked\00"
@n46 = private constant [19 x i8] c"class8_wide_select\00"
@n47 = private constant [19 x i8] c"class8_wide_masked\00"
@n48 = private constant [21 x i8] c"compare8_half_select\00"
@n49 = private constant [21 x i8] c"compare8_half_masked\00"
@n50 = private constant [21 x i8] c"compare8_most_select\00"
@n51 = private constant [21 x i8] c"compare8_most_masked\00"
@n52 = private constant [23 x i8] c"compare8_signed_select\00"
@n53 = private constant [23 x i8] c"compare8_signed_masked\00"
@n54 = private constant [20 x i8] c"compare8_and_select\00"
@n55 = private constant [20 x i8] c"compare8_and_masked\00"
@n56 = private constant [22 x i8] c"compare8_holes_select\00"
@n57 = private constant [22 x i8] c"compare8_holes_masked\00"
@n58 = private constant [21 x i8] c"compare8_down_select\00"
@n59 = private constant [21 x i8] c"compare8_down_masked\00"
@n60 = private constant [19 x i8] c"compare8_up_select\00"
@n61 = private constant [19 x i8] c"compare8_up_masked\00"
@n62 = private constant [21 x i8] c"compare8_wide_select\00"
@n63 = private constant [21 x i8] c"compare8_wide_masked\00"
@n64 = private constant [20 x i8] c"class16_half_select\00"
@n65 = private constant [20 x i8] c"class16_half_masked\00"
@n66 = private constant [20 x i8] c"class16_most_select\00"
@n67 = private constant [20 x i8] c"class16_most_masked\00"
@n68 = private constant [22 x i8] c"class16_signed_select\00"
@n69 = private constant [22 x i8] c"class16_signed_masked\00"
@n70 = private constant [19 x i8] c"class16_and_select\00"
@n71 = private constant [19 x i8] c"class16_and_masked\00"
@n72 = private constant [21 x i8] c"class16_holes_select\00"
@n73 = private constant [21 x i8] c"class16_holes_masked\00"
@n74 = private constant [20 x i8] c"class16_down_select\00"
@n75 = private constant [20 x i8] c"class16_down_masked\00"
@n76 = private constant [18 x i8] c"class16_up_select\00"
@n77 = private constant [18 x i8] c"class16_up_masked\00"
@n78 = private constant [20 x i8] c"class16_wide_select\00"
@n79 = private constant [20 x i8] c"class16_wide_masked\00"
@n80 = private constant [22 x i8] c"compare16_half_select\00"
@n81 = private constant [22 x i8] c"compare16_half_masked\00"
@n82 = private constant [22 x i8] c"compare16_most_select\00"
@n83 = private constant [22 x i8] c"compare16_most_masked\00"
@n84 = private constant [24 x i8] c"compare16_signed_select\00"
@n85 = private constant [24 x i8] c"compare16_signed_masked\00"
@n86 = private constant [21 x i8] c"compare16_and_select\00"
@n87 = private constant [21 x i8] c"compare16_and_masked\00"
@n88 = private constant [23 x i8] c"compare16_holes_select\00"
@n89 = private constant [23 x i8] c"compare16_holes_masked\00"
@n90 = private constant [22 x i8] c"compare16_down_select\00"
@n91 = private constant [22 x i8] c"compare16_down_masked\00"
@n92 = private constant [20 x i8] c"compare16_up_select\00"
@n93 = private constant [20 x i8] c"compare16_up_masked\00"
@n94 = private constant [22 x i8] c"compare16_wide_select\00"
@n95 = private constant [22 x i8] c"compare16_wide_masked\00"
@n96 = private constant [17 x i8] c"class16_low_of_8\00"
@n97 = private constant [22 x i8] c"class16_low_half_of_8\00"
@n98 = private constant [18 x i8] c"class16_high_of_8\00"
@n99 = private constant [19 x i8] c"compare16_low_of_8\00"
@n100 = private constant [24 x i8] c"compare16_low_half_of_8\00"
@n101 = private constant [20 x i8] c"compare16_high_of_8\00"
@n102 = private constant [15 x i8] c"regrouped_wide\00"
@n103 = private constant [18 x i8] c"regrouped_compare\00"
@names = private constant [104 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31, ptr @n32, ptr @n33, ptr @n34, ptr @n35, ptr @n36, ptr @n37, ptr @n38, ptr @n39, ptr @n40, ptr @n41, ptr @n42, ptr @n43, ptr @n44, ptr @n45, ptr @n46, ptr @n47, ptr @n48, ptr @n49, ptr @n50, ptr @n51, ptr @n52, ptr @n53, ptr @n54, ptr @n55, ptr @n56, ptr @n57, ptr @n58, ptr @n59, ptr @n60, ptr @n61, ptr @n62, ptr @n63, ptr @n64, ptr @n65, ptr @n66, ptr @n67, ptr @n68, ptr @n69, ptr @n70, ptr @n71, ptr @n72, ptr @n73, ptr @n74, ptr @n75, ptr @n76, ptr @n77, ptr @n78, ptr @n79, ptr @n80, ptr @n81, ptr @n82, ptr @n83, ptr @n84, ptr @n85, ptr @n86, ptr @n87, ptr @n88, ptr @n89, ptr @n90, ptr @n91, ptr @n92, ptr @n93, ptr @n94, ptr @n95, ptr @n96, ptr @n97, ptr @n98, ptr @n99, ptr @n100, ptr @n101, ptr @n102, ptr @n103]
@ours = private constant [104 x ptr] [ptr @t_class4_half_select, ptr @t_class4_half_masked, ptr @t_class4_most_select, ptr @t_class4_most_masked, ptr @t_class4_signed_select, ptr @t_class4_signed_masked, ptr @t_class4_and_select, ptr @t_class4_and_masked, ptr @t_class4_holes_select, ptr @t_class4_holes_masked, ptr @t_class4_down_select, ptr @t_class4_down_masked, ptr @t_class4_up_select, ptr @t_class4_up_masked, ptr @t_class4_wide_select, ptr @t_class4_wide_masked, ptr @t_compare4_half_select, ptr @t_compare4_half_masked, ptr @t_compare4_most_select, ptr @t_compare4_most_masked, ptr @t_compare4_signed_select, ptr @t_compare4_signed_masked, ptr @t_compare4_and_select, ptr @t_compare4_and_masked, ptr @t_compare4_holes_select, ptr @t_compare4_holes_masked, ptr @t_compare4_down_select, ptr @t_compare4_down_masked, ptr @t_compare4_up_select, ptr @t_compare4_up_masked, ptr @t_compare4_wide_select, ptr @t_compare4_wide_masked, ptr @t_class8_half_select, ptr @t_class8_half_masked, ptr @t_class8_most_select, ptr @t_class8_most_masked, ptr @t_class8_signed_select, ptr @t_class8_signed_masked, ptr @t_class8_and_select, ptr @t_class8_and_masked, ptr @t_class8_holes_select, ptr @t_class8_holes_masked, ptr @t_class8_down_select, ptr @t_class8_down_masked, ptr @t_class8_up_select, ptr @t_class8_up_masked, ptr @t_class8_wide_select, ptr @t_class8_wide_masked, ptr @t_compare8_half_select, ptr @t_compare8_half_masked, ptr @t_compare8_most_select, ptr @t_compare8_most_masked, ptr @t_compare8_signed_select, ptr @t_compare8_signed_masked, ptr @t_compare8_and_select, ptr @t_compare8_and_masked, ptr @t_compare8_holes_select, ptr @t_compare8_holes_masked, ptr @t_compare8_down_select, ptr @t_compare8_down_masked, ptr @t_compare8_up_select, ptr @t_compare8_up_masked, ptr @t_compare8_wide_select, ptr @t_compare8_wide_masked, ptr @t_class16_half_select, ptr @t_class16_half_masked, ptr @t_class16_most_select, ptr @t_class16_most_masked, ptr @t_class16_signed_select, ptr @t_class16_signed_masked, ptr @t_class16_and_select, ptr @t_class16_and_masked, ptr @t_class16_holes_select, ptr @t_class16_holes_masked, ptr @t_class16_down_select, ptr @t_class16_down_masked, ptr @t_class16_up_select, ptr @t_class16_up_masked, ptr @t_class16_wide_select, ptr @t_class16_wide_masked, ptr @t_compare16_half_select, ptr @t_compare16_half_masked, ptr @t_compare16_most_select, ptr @t_compare16_most_masked, ptr @t_compare16_signed_select, ptr @t_compare16_signed_masked, ptr @t_compare16_and_select, ptr @t_compare16_and_masked, ptr @t_compare16_holes_select, ptr @t_compare16_holes_masked, ptr @t_compare16_down_select, ptr @t_compare16_down_masked, ptr @t_compare16_up_select, ptr @t_compare16_up_masked, ptr @t_compare16_wide_select, ptr @t_compare16_wide_masked, ptr @t_class16_low_of_8, ptr @t_class16_low_half_of_8, ptr @t_class16_high_of_8, ptr @t_compare16_low_of_8, ptr @t_compare16_low_half_of_8, ptr @t_compare16_high_of_8, ptr @t_regrouped_wide, ptr @t_regrouped_compare]
@theirs = private constant [104 x ptr] [ptr @o_class4_half_select, ptr @o_class4_half_masked, ptr @o_class4_most_select, ptr @o_class4_most_masked, ptr @o_class4_signed_select, ptr @o_class4_signed_masked, ptr @o_class4_and_select, ptr @o_class4_and_masked, ptr @o_class4_holes_select, ptr @o_class4_holes_masked, ptr @o_class4_down_select, ptr @o_class4_down_masked, ptr @o_class4_up_select, ptr @o_class4_up_masked, ptr @o_class4_wide_select, ptr @o_class4_wide_masked, ptr @o_compare4_half_select, ptr @o_compare4_half_masked, ptr @o_compare4_most_select, ptr @o_compare4_most_masked, ptr @o_compare4_signed_select, ptr @o_compare4_signed_masked, ptr @o_compare4_and_select, ptr @o_compare4_and_masked, ptr @o_compare4_holes_select, ptr @o_compare4_holes_masked, ptr @o_compare4_down_select, ptr @o_compare4_down_masked, ptr @o_compare4_up_select, ptr @o_compare4_up_masked, ptr @o_compare4_wide_select, ptr @o_compare4_wide_masked, ptr @o_class8_half_select, ptr @o_class8_half_masked, ptr @o_class8_most_select, ptr @o_class8_most_masked, ptr @o_class8_signed_select, ptr @o_class8_signed_masked, ptr @o_class8_and_select, ptr @o_class8_and_masked, ptr @o_class8_holes_select, ptr @o_class8_holes_masked, ptr @o_class8_down_select, ptr @o_class8_down_masked, ptr @o_class8_up_select, ptr @o_class8_up_masked, ptr @o_class8_wide_select, ptr @o_class8_wide_masked, ptr @o_compare8_half_select, ptr @o_compare8_half_masked, ptr @o_compare8_most_select, ptr @o_compare8_most_masked, ptr @o_compare8_signed_select, ptr @o_compare8_signed_masked, ptr @o_compare8_and_select, ptr @o_compare8_and_masked, ptr @o_compare8_holes_select, ptr @o_compare8_holes_masked, ptr @o_compare8_down_select, ptr @o_compare8_down_masked, ptr @o_compare8_up_select, ptr @o_compare8_up_masked, ptr @o_compare8_wide_select, ptr @o_compare8_wide_masked, ptr @o_class16_half_select, ptr @o_class16_half_masked, ptr @o_class16_most_select, ptr @o_class16_most_masked, ptr @o_class16_signed_select, ptr @o_class16_signed_masked, ptr @o_class16_and_select, ptr @o_class16_and_masked, ptr @o_class16_holes_select, ptr @o_class16_holes_masked, ptr @o_class16_down_select, ptr @o_class16_down_masked, ptr @o_class16_up_select, ptr @o_class16_up_masked, ptr @o_class16_wide_select, ptr @o_class16_wide_masked, ptr @o_compare16_half_select, ptr @o_compare16_half_masked, ptr @o_compare16_most_select, ptr @o_compare16_most_masked, ptr @o_compare16_signed_select, ptr @o_compare16_signed_masked, ptr @o_compare16_and_select, ptr @o_compare16_and_masked, ptr @o_compare16_holes_select, ptr @o_compare16_holes_masked, ptr @o_compare16_down_select, ptr @o_compare16_down_masked, ptr @o_compare16_up_select, ptr @o_compare16_up_masked, ptr @o_compare16_wide_select, ptr @o_compare16_wide_masked, ptr @o_class16_low_of_8, ptr @o_class16_low_half_of_8, ptr @o_class16_high_of_8, ptr @o_compare16_low_of_8, ptr @o_compare16_low_half_of_8, ptr @o_compare16_high_of_8, ptr @o_regrouped_wide, ptr @o_regrouped_compare]
@inputs = private constant [96 x float] [float -3.0, float -4.0, float -5.0, float -6.0, float -7.0, float -8.0, float -9.0, float -10.0, float -11.0, float -12.0, float -13.0, float -14.0, float -15.0, float -16.0, float -17.0, float -18.0, float 3.0, float -4.0, float 5.0, float -6.0, float 7.0, float -8.0, float 9.0, float -10.0, float 11.0, float -12.0, float 13.0, float -14.0, float 15.0, float -16.0, float 17.0, float -18.0, float -3.0, float -4.0, float -5.0, float -6.0, float -7.0, float -8.0, float -9.0, float -10.0, float 11.0, float 12.0, float 13.0, float 14.0, float 15.0, float 16.0, float 17.0, float 18.0, float -3.0, float -4.0, float -5.0, float 6.0, float 7.0, float -8.0, float -9.0, float 10.0, float -11.0, float -12.0, float 13.0, float -14.0, float 15.0, float -16.0, float 17.0, float -18.0, float 3.0, float 4.0, float -5.0, float 6.0, float 7.0, float -8.0, float 9.0, float -10.0, float -11.0, float -12.0, float 13.0, float -14.0, float 15.0, float 16.0, float 17.0, float 18.0, float -3.0, float 4.0, float -5.0, float 6.0, float 7.0, float -8.0, float -9.0, float -10.0, float 11.0, float -12.0, float 13.0, float -14.0, float -15.0, float -16.0, float -17.0, float -18.0]
@a = internal global [64 x i8] zeroinitializer
@b = internal global [64 x i8] zeroinitializer

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare ptr @memset(ptr, i32, i64)
declare void @t_class4_half_select(ptr, ptr)
declare void @o_class4_half_select(ptr, ptr)
declare void @t_class4_half_masked(ptr, ptr)
declare void @o_class4_half_masked(ptr, ptr)
declare void @t_class4_most_select(ptr, ptr)
declare void @o_class4_most_select(ptr, ptr)
declare void @t_class4_most_masked(ptr, ptr)
declare void @o_class4_most_masked(ptr, ptr)
declare void @t_class4_signed_select(ptr, ptr)
declare void @o_class4_signed_select(ptr, ptr)
declare void @t_class4_signed_masked(ptr, ptr)
declare void @o_class4_signed_masked(ptr, ptr)
declare void @t_class4_and_select(ptr, ptr)
declare void @o_class4_and_select(ptr, ptr)
declare void @t_class4_and_masked(ptr, ptr)
declare void @o_class4_and_masked(ptr, ptr)
declare void @t_class4_holes_select(ptr, ptr)
declare void @o_class4_holes_select(ptr, ptr)
declare void @t_class4_holes_masked(ptr, ptr)
declare void @o_class4_holes_masked(ptr, ptr)
declare void @t_class4_down_select(ptr, ptr)
declare void @o_class4_down_select(ptr, ptr)
declare void @t_class4_down_masked(ptr, ptr)
declare void @o_class4_down_masked(ptr, ptr)
declare void @t_class4_up_select(ptr, ptr)
declare void @o_class4_up_select(ptr, ptr)
declare void @t_class4_up_masked(ptr, ptr)
declare void @o_class4_up_masked(ptr, ptr)
declare void @t_class4_wide_select(ptr, ptr)
declare void @o_class4_wide_select(ptr, ptr)
declare void @t_class4_wide_masked(ptr, ptr)
declare void @o_class4_wide_masked(ptr, ptr)
declare void @t_compare4_half_select(ptr, ptr)
declare void @o_compare4_half_select(ptr, ptr)
declare void @t_compare4_half_masked(ptr, ptr)
declare void @o_compare4_half_masked(ptr, ptr)
declare void @t_compare4_most_select(ptr, ptr)
declare void @o_compare4_most_select(ptr, ptr)
declare void @t_compare4_most_masked(ptr, ptr)
declare void @o_compare4_most_masked(ptr, ptr)
declare void @t_compare4_signed_select(ptr, ptr)
declare void @o_compare4_signed_select(ptr, ptr)
declare void @t_compare4_signed_masked(ptr, ptr)
declare void @o_compare4_signed_masked(ptr, ptr)
declare void @t_compare4_and_select(ptr, ptr)
declare void @o_compare4_and_select(ptr, ptr)
declare void @t_compare4_and_masked(ptr, ptr)
declare void @o_compare4_and_masked(ptr, ptr)
declare void @t_compare4_holes_select(ptr, ptr)
declare void @o_compare4_holes_select(ptr, ptr)
declare void @t_compare4_holes_masked(ptr, ptr)
declare void @o_compare4_holes_masked(ptr, ptr)
declare void @t_compare4_down_select(ptr, ptr)
declare void @o_compare4_down_select(ptr, ptr)
declare void @t_compare4_down_masked(ptr, ptr)
declare void @o_compare4_down_masked(ptr, ptr)
declare void @t_compare4_up_select(ptr, ptr)
declare void @o_compare4_up_select(ptr, ptr)
declare void @t_compare4_up_masked(ptr, ptr)
declare void @o_compare4_up_masked(ptr, ptr)
declare void @t_compare4_wide_select(ptr, ptr)
declare void @o_compare4_wide_select(ptr, ptr)
declare void @t_compare4_wide_masked(ptr, ptr)
declare void @o_compare4_wide_masked(ptr, ptr)
declare void @t_class8_half_select(ptr, ptr)
declare void @o_class8_half_select(ptr, ptr)
declare void @t_class8_half_masked(ptr, ptr)
declare void @o_class8_half_masked(ptr, ptr)
declare void @t_class8_most_select(ptr, ptr)
declare void @o_class8_most_select(ptr, ptr)
declare void @t_class8_most_masked(ptr, ptr)
declare void @o_class8_most_masked(ptr, ptr)
declare void @t_class8_signed_select(ptr, ptr)
declare void @o_class8_signed_select(ptr, ptr)
declare void @t_class8_signed_masked(ptr, ptr)
declare void @o_class8_signed_masked(ptr, ptr)
declare void @t_class8_and_select(ptr, ptr)
declare void @o_class8_and_select(ptr, ptr)
declare void @t_class8_and_masked(ptr, ptr)
declare void @o_class8_and_masked(ptr, ptr)
declare void @t_class8_holes_select(ptr, ptr)
declare void @o_class8_holes_select(ptr, ptr)
declare void @t_class8_holes_masked(ptr, ptr)
declare void @o_class8_holes_masked(ptr, ptr)
declare void @t_class8_down_select(ptr, ptr)
declare void @o_class8_down_select(ptr, ptr)
declare void @t_class8_down_masked(ptr, ptr)
declare void @o_class8_down_masked(ptr, ptr)
declare void @t_class8_up_select(ptr, ptr)
declare void @o_class8_up_select(ptr, ptr)
declare void @t_class8_up_masked(ptr, ptr)
declare void @o_class8_up_masked(ptr, ptr)
declare void @t_class8_wide_select(ptr, ptr)
declare void @o_class8_wide_select(ptr, ptr)
declare void @t_class8_wide_masked(ptr, ptr)
declare void @o_class8_wide_masked(ptr, ptr)
declare void @t_compare8_half_select(ptr, ptr)
declare void @o_compare8_half_select(ptr, ptr)
declare void @t_compare8_half_masked(ptr, ptr)
declare void @o_compare8_half_masked(ptr, ptr)
declare void @t_compare8_most_select(ptr, ptr)
declare void @o_compare8_most_select(ptr, ptr)
declare void @t_compare8_most_masked(ptr, ptr)
declare void @o_compare8_most_masked(ptr, ptr)
declare void @t_compare8_signed_select(ptr, ptr)
declare void @o_compare8_signed_select(ptr, ptr)
declare void @t_compare8_signed_masked(ptr, ptr)
declare void @o_compare8_signed_masked(ptr, ptr)
declare void @t_compare8_and_select(ptr, ptr)
declare void @o_compare8_and_select(ptr, ptr)
declare void @t_compare8_and_masked(ptr, ptr)
declare void @o_compare8_and_masked(ptr, ptr)
declare void @t_compare8_holes_select(ptr, ptr)
declare void @o_compare8_holes_select(ptr, ptr)
declare void @t_compare8_holes_masked(ptr, ptr)
declare void @o_compare8_holes_masked(ptr, ptr)
declare void @t_compare8_down_select(ptr, ptr)
declare void @o_compare8_down_select(ptr, ptr)
declare void @t_compare8_down_masked(ptr, ptr)
declare void @o_compare8_down_masked(ptr, ptr)
declare void @t_compare8_up_select(ptr, ptr)
declare void @o_compare8_up_select(ptr, ptr)
declare void @t_compare8_up_masked(ptr, ptr)
declare void @o_compare8_up_masked(ptr, ptr)
declare void @t_compare8_wide_select(ptr, ptr)
declare void @o_compare8_wide_select(ptr, ptr)
declare void @t_compare8_wide_masked(ptr, ptr)
declare void @o_compare8_wide_masked(ptr, ptr)
declare void @t_class16_half_select(ptr, ptr)
declare void @o_class16_half_select(ptr, ptr)
declare void @t_class16_half_masked(ptr, ptr)
declare void @o_class16_half_masked(ptr, ptr)
declare void @t_class16_most_select(ptr, ptr)
declare void @o_class16_most_select(ptr, ptr)
declare void @t_class16_most_masked(ptr, ptr)
declare void @o_class16_most_masked(ptr, ptr)
declare void @t_class16_signed_select(ptr, ptr)
declare void @o_class16_signed_select(ptr, ptr)
declare void @t_class16_signed_masked(ptr, ptr)
declare void @o_class16_signed_masked(ptr, ptr)
declare void @t_class16_and_select(ptr, ptr)
declare void @o_class16_and_select(ptr, ptr)
declare void @t_class16_and_masked(ptr, ptr)
declare void @o_class16_and_masked(ptr, ptr)
declare void @t_class16_holes_select(ptr, ptr)
declare void @o_class16_holes_select(ptr, ptr)
declare void @t_class16_holes_masked(ptr, ptr)
declare void @o_class16_holes_masked(ptr, ptr)
declare void @t_class16_down_select(ptr, ptr)
declare void @o_class16_down_select(ptr, ptr)
declare void @t_class16_down_masked(ptr, ptr)
declare void @o_class16_down_masked(ptr, ptr)
declare void @t_class16_up_select(ptr, ptr)
declare void @o_class16_up_select(ptr, ptr)
declare void @t_class16_up_masked(ptr, ptr)
declare void @o_class16_up_masked(ptr, ptr)
declare void @t_class16_wide_select(ptr, ptr)
declare void @o_class16_wide_select(ptr, ptr)
declare void @t_class16_wide_masked(ptr, ptr)
declare void @o_class16_wide_masked(ptr, ptr)
declare void @t_compare16_half_select(ptr, ptr)
declare void @o_compare16_half_select(ptr, ptr)
declare void @t_compare16_half_masked(ptr, ptr)
declare void @o_compare16_half_masked(ptr, ptr)
declare void @t_compare16_most_select(ptr, ptr)
declare void @o_compare16_most_select(ptr, ptr)
declare void @t_compare16_most_masked(ptr, ptr)
declare void @o_compare16_most_masked(ptr, ptr)
declare void @t_compare16_signed_select(ptr, ptr)
declare void @o_compare16_signed_select(ptr, ptr)
declare void @t_compare16_signed_masked(ptr, ptr)
declare void @o_compare16_signed_masked(ptr, ptr)
declare void @t_compare16_and_select(ptr, ptr)
declare void @o_compare16_and_select(ptr, ptr)
declare void @t_compare16_and_masked(ptr, ptr)
declare void @o_compare16_and_masked(ptr, ptr)
declare void @t_compare16_holes_select(ptr, ptr)
declare void @o_compare16_holes_select(ptr, ptr)
declare void @t_compare16_holes_masked(ptr, ptr)
declare void @o_compare16_holes_masked(ptr, ptr)
declare void @t_compare16_down_select(ptr, ptr)
declare void @o_compare16_down_select(ptr, ptr)
declare void @t_compare16_down_masked(ptr, ptr)
declare void @o_compare16_down_masked(ptr, ptr)
declare void @t_compare16_up_select(ptr, ptr)
declare void @o_compare16_up_select(ptr, ptr)
declare void @t_compare16_up_masked(ptr, ptr)
declare void @o_compare16_up_masked(ptr, ptr)
declare void @t_compare16_wide_select(ptr, ptr)
declare void @o_compare16_wide_select(ptr, ptr)
declare void @t_compare16_wide_masked(ptr, ptr)
declare void @o_compare16_wide_masked(ptr, ptr)
declare void @t_class16_low_of_8(ptr, ptr)
declare void @o_class16_low_of_8(ptr, ptr)
declare void @t_class16_low_half_of_8(ptr, ptr)
declare void @o_class16_low_half_of_8(ptr, ptr)
declare void @t_class16_high_of_8(ptr, ptr)
declare void @o_class16_high_of_8(ptr, ptr)
declare void @t_compare16_low_of_8(ptr, ptr)
declare void @o_compare16_low_of_8(ptr, ptr)
declare void @t_compare16_low_half_of_8(ptr, ptr)
declare void @o_compare16_low_half_of_8(ptr, ptr)
declare void @t_compare16_high_of_8(ptr, ptr)
declare void @o_compare16_high_of_8(ptr, ptr)
declare void @t_regrouped_wide(ptr, ptr)
declare void @o_regrouped_wide(ptr, ptr)
declare void @t_regrouped_compare(ptr, ptr)
declare void @o_regrouped_compare(ptr, ptr)

define internal i32 @check(i64 %k) {
entry:
  %name.at = getelementptr ptr, ptr @names, i64 %k
  %our.at = getelementptr ptr, ptr @ours, i64 %k
  %their.at = getelementptr ptr, ptr @theirs, i64 %k
  %name = load ptr, ptr %name.at
  %our = load ptr, ptr %our.at
  %their = load ptr, ptr %their.at
  br label %row

row:
  %i = phi i64 [ 0, %entry ], [ %i.next, %same ]
  %input = getelementptr [16 x float], ptr @inputs, i64 %i
  %s0 = call ptr @memset(ptr @a, i32 85, i64 64)
  %s1 = call ptr @memset(ptr @b, i32 85, i64 64)
  call void %our(ptr %input, ptr @a)
  call void %their(ptr %input, ptr @b)
  %order = call i32 @memcmp(ptr @a, ptr @b, i64 64)
  %equal = icmp eq i32 %order, 0
  br i1 %equal, label %same, label %failed

same:
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 6
  br i1 %done, label %exit, label %row

failed:
  %printed = call i32 @puts(ptr %name)
  br label %exit

exit:
  %bad = phi i32 [ 0, %same ], [ 1, %failed ]
  ret i32 %bad
}

define i32 @main() {
entry:
  br label %loop

loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %bad = call i32 @check(i64 %k)
  %sum.next = add i32 %sum, %bad
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, 104
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %sum.next
}
