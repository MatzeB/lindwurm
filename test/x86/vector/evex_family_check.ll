target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"


@n0 = private unnamed_addr constant [21 x i8] c"mask_rndscale_ps_128\00"
@n1 = private unnamed_addr constant [25 x i8] c"mask_rndscale_ps_128_mem\00"
@n2 = private unnamed_addr constant [21 x i8] c"mask_rndscale_ps_256\00"
@n3 = private unnamed_addr constant [25 x i8] c"mask_rndscale_ps_256_mem\00"
@n4 = private unnamed_addr constant [21 x i8] c"mask_rndscale_ps_512\00"
@n5 = private unnamed_addr constant [25 x i8] c"mask_rndscale_ps_512_mem\00"
@n6 = private unnamed_addr constant [19 x i8] c"mask_getexp_ps_128\00"
@n7 = private unnamed_addr constant [23 x i8] c"mask_getexp_ps_128_mem\00"
@n8 = private unnamed_addr constant [19 x i8] c"mask_getexp_ps_256\00"
@n9 = private unnamed_addr constant [23 x i8] c"mask_getexp_ps_256_mem\00"
@n10 = private unnamed_addr constant [19 x i8] c"mask_getexp_ps_512\00"
@n11 = private unnamed_addr constant [23 x i8] c"mask_getexp_ps_512_mem\00"
@n12 = private unnamed_addr constant [20 x i8] c"mask_getmant_ps_128\00"
@n13 = private unnamed_addr constant [24 x i8] c"mask_getmant_ps_128_mem\00"
@n14 = private unnamed_addr constant [20 x i8] c"mask_getmant_ps_256\00"
@n15 = private unnamed_addr constant [24 x i8] c"mask_getmant_ps_256_mem\00"
@n16 = private unnamed_addr constant [20 x i8] c"mask_getmant_ps_512\00"
@n17 = private unnamed_addr constant [24 x i8] c"mask_getmant_ps_512_mem\00"
@n18 = private unnamed_addr constant [19 x i8] c"mask_reduce_ps_128\00"
@n19 = private unnamed_addr constant [23 x i8] c"mask_reduce_ps_128_mem\00"
@n20 = private unnamed_addr constant [19 x i8] c"mask_reduce_ps_256\00"
@n21 = private unnamed_addr constant [23 x i8] c"mask_reduce_ps_256_mem\00"
@n22 = private unnamed_addr constant [19 x i8] c"mask_reduce_ps_512\00"
@n23 = private unnamed_addr constant [23 x i8] c"mask_reduce_ps_512_mem\00"
@n24 = private unnamed_addr constant [18 x i8] c"mask_range_ps_128\00"
@n25 = private unnamed_addr constant [22 x i8] c"mask_range_ps_128_mem\00"
@n26 = private unnamed_addr constant [18 x i8] c"mask_range_ps_256\00"
@n27 = private unnamed_addr constant [22 x i8] c"mask_range_ps_256_mem\00"
@n28 = private unnamed_addr constant [18 x i8] c"mask_range_ps_512\00"
@n29 = private unnamed_addr constant [22 x i8] c"mask_range_ps_512_mem\00"
@n30 = private unnamed_addr constant [19 x i8] c"mask_scalef_ps_128\00"
@n31 = private unnamed_addr constant [23 x i8] c"mask_scalef_ps_128_mem\00"
@n32 = private unnamed_addr constant [19 x i8] c"mask_scalef_ps_256\00"
@n33 = private unnamed_addr constant [23 x i8] c"mask_scalef_ps_256_mem\00"
@n34 = private unnamed_addr constant [19 x i8] c"mask_scalef_ps_512\00"
@n35 = private unnamed_addr constant [23 x i8] c"mask_scalef_ps_512_mem\00"
@n36 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_ps_128\00"
@n37 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_ps_128_mem\00"
@n38 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_ps_128\00"
@n39 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_ps_128_mem\00"
@n40 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_ps_256\00"
@n41 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_ps_256_mem\00"
@n42 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_ps_256\00"
@n43 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_ps_256_mem\00"
@n44 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_ps_512\00"
@n45 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_ps_512_mem\00"
@n46 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_ps_512\00"
@n47 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_ps_512_mem\00"
@n48 = private unnamed_addr constant [15 x i8] c"fpclass_ps_128\00"
@n49 = private unnamed_addr constant [15 x i8] c"fpclass_ps_256\00"
@n50 = private unnamed_addr constant [15 x i8] c"fpclass_ps_512\00"
@n51 = private unnamed_addr constant [17 x i8] c"vfmaddsub_ps_512\00"
@n52 = private unnamed_addr constant [21 x i8] c"mask_rndscale_pd_128\00"
@n53 = private unnamed_addr constant [25 x i8] c"mask_rndscale_pd_128_mem\00"
@n54 = private unnamed_addr constant [21 x i8] c"mask_rndscale_pd_256\00"
@n55 = private unnamed_addr constant [25 x i8] c"mask_rndscale_pd_256_mem\00"
@n56 = private unnamed_addr constant [21 x i8] c"mask_rndscale_pd_512\00"
@n57 = private unnamed_addr constant [25 x i8] c"mask_rndscale_pd_512_mem\00"
@n58 = private unnamed_addr constant [19 x i8] c"mask_getexp_pd_128\00"
@n59 = private unnamed_addr constant [23 x i8] c"mask_getexp_pd_128_mem\00"
@n60 = private unnamed_addr constant [19 x i8] c"mask_getexp_pd_256\00"
@n61 = private unnamed_addr constant [23 x i8] c"mask_getexp_pd_256_mem\00"
@n62 = private unnamed_addr constant [19 x i8] c"mask_getexp_pd_512\00"
@n63 = private unnamed_addr constant [23 x i8] c"mask_getexp_pd_512_mem\00"
@n64 = private unnamed_addr constant [20 x i8] c"mask_getmant_pd_128\00"
@n65 = private unnamed_addr constant [24 x i8] c"mask_getmant_pd_128_mem\00"
@n66 = private unnamed_addr constant [20 x i8] c"mask_getmant_pd_256\00"
@n67 = private unnamed_addr constant [24 x i8] c"mask_getmant_pd_256_mem\00"
@n68 = private unnamed_addr constant [20 x i8] c"mask_getmant_pd_512\00"
@n69 = private unnamed_addr constant [24 x i8] c"mask_getmant_pd_512_mem\00"
@n70 = private unnamed_addr constant [19 x i8] c"mask_reduce_pd_128\00"
@n71 = private unnamed_addr constant [23 x i8] c"mask_reduce_pd_128_mem\00"
@n72 = private unnamed_addr constant [19 x i8] c"mask_reduce_pd_256\00"
@n73 = private unnamed_addr constant [23 x i8] c"mask_reduce_pd_256_mem\00"
@n74 = private unnamed_addr constant [19 x i8] c"mask_reduce_pd_512\00"
@n75 = private unnamed_addr constant [23 x i8] c"mask_reduce_pd_512_mem\00"
@n76 = private unnamed_addr constant [18 x i8] c"mask_range_pd_128\00"
@n77 = private unnamed_addr constant [22 x i8] c"mask_range_pd_128_mem\00"
@n78 = private unnamed_addr constant [18 x i8] c"mask_range_pd_256\00"
@n79 = private unnamed_addr constant [22 x i8] c"mask_range_pd_256_mem\00"
@n80 = private unnamed_addr constant [18 x i8] c"mask_range_pd_512\00"
@n81 = private unnamed_addr constant [22 x i8] c"mask_range_pd_512_mem\00"
@n82 = private unnamed_addr constant [19 x i8] c"mask_scalef_pd_128\00"
@n83 = private unnamed_addr constant [23 x i8] c"mask_scalef_pd_128_mem\00"
@n84 = private unnamed_addr constant [19 x i8] c"mask_scalef_pd_256\00"
@n85 = private unnamed_addr constant [23 x i8] c"mask_scalef_pd_256_mem\00"
@n86 = private unnamed_addr constant [19 x i8] c"mask_scalef_pd_512\00"
@n87 = private unnamed_addr constant [23 x i8] c"mask_scalef_pd_512_mem\00"
@n88 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_pd_128\00"
@n89 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_pd_128_mem\00"
@n90 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_pd_128\00"
@n91 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_pd_128_mem\00"
@n92 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_pd_256\00"
@n93 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_pd_256_mem\00"
@n94 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_pd_256\00"
@n95 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_pd_256_mem\00"
@n96 = private unnamed_addr constant [21 x i8] c"mask_fixupimm_pd_512\00"
@n97 = private unnamed_addr constant [25 x i8] c"mask_fixupimm_pd_512_mem\00"
@n98 = private unnamed_addr constant [22 x i8] c"maskz_fixupimm_pd_512\00"
@n99 = private unnamed_addr constant [26 x i8] c"maskz_fixupimm_pd_512_mem\00"
@n100 = private unnamed_addr constant [15 x i8] c"fpclass_pd_128\00"
@n101 = private unnamed_addr constant [15 x i8] c"fpclass_pd_256\00"
@n102 = private unnamed_addr constant [15 x i8] c"fpclass_pd_512\00"
@n103 = private unnamed_addr constant [17 x i8] c"vfmaddsub_pd_512\00"
@n104 = private unnamed_addr constant [14 x i8] c"vcvtps2ph_128\00"
@n105 = private unnamed_addr constant [12 x i8] c"psllv_w_128\00"
@n106 = private unnamed_addr constant [12 x i8] c"psrlv_w_128\00"
@n107 = private unnamed_addr constant [12 x i8] c"psrav_w_128\00"
@n108 = private unnamed_addr constant [12 x i8] c"psrav_q_128\00"
@n109 = private unnamed_addr constant [13 x i8] c"dbpsadbw_128\00"
@n110 = private unnamed_addr constant [11 x i8] c"psra_q_128\00"
@n111 = private unnamed_addr constant [14 x i8] c"vcvtps2ph_256\00"
@n112 = private unnamed_addr constant [12 x i8] c"psllv_w_256\00"
@n113 = private unnamed_addr constant [12 x i8] c"psrlv_w_256\00"
@n114 = private unnamed_addr constant [12 x i8] c"psrav_w_256\00"
@n115 = private unnamed_addr constant [12 x i8] c"psrav_q_256\00"
@n116 = private unnamed_addr constant [13 x i8] c"dbpsadbw_256\00"
@n117 = private unnamed_addr constant [11 x i8] c"psra_q_256\00"
@n118 = private unnamed_addr constant [14 x i8] c"vcvtps2ph_512\00"
@n119 = private unnamed_addr constant [12 x i8] c"psllv_w_512\00"
@n120 = private unnamed_addr constant [12 x i8] c"psrlv_w_512\00"
@n121 = private unnamed_addr constant [12 x i8] c"psrav_w_512\00"
@n122 = private unnamed_addr constant [12 x i8] c"psrav_q_512\00"
@n123 = private unnamed_addr constant [12 x i8] c"pmulh_w_512\00"
@n124 = private unnamed_addr constant [13 x i8] c"pmulhu_w_512\00"
@n125 = private unnamed_addr constant [13 x i8] c"dbpsadbw_512\00"
@n126 = private unnamed_addr constant [11 x i8] c"cut_scalef\00"
@n127 = private unnamed_addr constant [10 x i8] c"cut_range\00"
@n128 = private unnamed_addr constant [13 x i8] c"cut_dbpsadbw\00"
@n129 = private unnamed_addr constant [10 x i8] c"cut_psllv\00"
@n130 = private unnamed_addr constant [10 x i8] c"cut_pmulh\00"
@n131 = private unnamed_addr constant [10 x i8] c"cut_psrav\00"
@n132 = private unnamed_addr constant [14 x i8] c"cut_vfmaddsub\00"
@n133 = private unnamed_addr constant [13 x i8] c"cut_fixupimm\00"
@n134 = private unnamed_addr constant [11 x i8] c"cut_getexp\00"
@n135 = private unnamed_addr constant [19 x i8] c"cut_fpclass_ps_512\00"
@n136 = private unnamed_addr constant [19 x i8] c"cut_fpclass_pd_256\00"
@t_table = private constant [137 x ptr] [ptr @t_mask_rndscale_ps_128, ptr @t_mask_rndscale_ps_128_mem, ptr @t_mask_rndscale_ps_256, ptr @t_mask_rndscale_ps_256_mem, ptr @t_mask_rndscale_ps_512, ptr @t_mask_rndscale_ps_512_mem, ptr @t_mask_getexp_ps_128, ptr @t_mask_getexp_ps_128_mem, ptr @t_mask_getexp_ps_256, ptr @t_mask_getexp_ps_256_mem, ptr @t_mask_getexp_ps_512, ptr @t_mask_getexp_ps_512_mem, ptr @t_mask_getmant_ps_128, ptr @t_mask_getmant_ps_128_mem, ptr @t_mask_getmant_ps_256, ptr @t_mask_getmant_ps_256_mem, ptr @t_mask_getmant_ps_512, ptr @t_mask_getmant_ps_512_mem, ptr @t_mask_reduce_ps_128, ptr @t_mask_reduce_ps_128_mem, ptr @t_mask_reduce_ps_256, ptr @t_mask_reduce_ps_256_mem, ptr @t_mask_reduce_ps_512, ptr @t_mask_reduce_ps_512_mem, ptr @t_mask_range_ps_128, ptr @t_mask_range_ps_128_mem, ptr @t_mask_range_ps_256, ptr @t_mask_range_ps_256_mem, ptr @t_mask_range_ps_512, ptr @t_mask_range_ps_512_mem, ptr @t_mask_scalef_ps_128, ptr @t_mask_scalef_ps_128_mem, ptr @t_mask_scalef_ps_256, ptr @t_mask_scalef_ps_256_mem, ptr @t_mask_scalef_ps_512, ptr @t_mask_scalef_ps_512_mem, ptr @t_mask_fixupimm_ps_128, ptr @t_mask_fixupimm_ps_128_mem, ptr @t_maskz_fixupimm_ps_128, ptr @t_maskz_fixupimm_ps_128_mem, ptr @t_mask_fixupimm_ps_256, ptr @t_mask_fixupimm_ps_256_mem, ptr @t_maskz_fixupimm_ps_256, ptr @t_maskz_fixupimm_ps_256_mem, ptr @t_mask_fixupimm_ps_512, ptr @t_mask_fixupimm_ps_512_mem, ptr @t_maskz_fixupimm_ps_512, ptr @t_maskz_fixupimm_ps_512_mem, ptr @t_fpclass_ps_128, ptr @t_fpclass_ps_256, ptr @t_fpclass_ps_512, ptr @t_vfmaddsub_ps_512, ptr @t_mask_rndscale_pd_128, ptr @t_mask_rndscale_pd_128_mem, ptr @t_mask_rndscale_pd_256, ptr @t_mask_rndscale_pd_256_mem, ptr @t_mask_rndscale_pd_512, ptr @t_mask_rndscale_pd_512_mem, ptr @t_mask_getexp_pd_128, ptr @t_mask_getexp_pd_128_mem, ptr @t_mask_getexp_pd_256, ptr @t_mask_getexp_pd_256_mem, ptr @t_mask_getexp_pd_512, ptr @t_mask_getexp_pd_512_mem, ptr @t_mask_getmant_pd_128, ptr @t_mask_getmant_pd_128_mem, ptr @t_mask_getmant_pd_256, ptr @t_mask_getmant_pd_256_mem, ptr @t_mask_getmant_pd_512, ptr @t_mask_getmant_pd_512_mem, ptr @t_mask_reduce_pd_128, ptr @t_mask_reduce_pd_128_mem, ptr @t_mask_reduce_pd_256, ptr @t_mask_reduce_pd_256_mem, ptr @t_mask_reduce_pd_512, ptr @t_mask_reduce_pd_512_mem, ptr @t_mask_range_pd_128, ptr @t_mask_range_pd_128_mem, ptr @t_mask_range_pd_256, ptr @t_mask_range_pd_256_mem, ptr @t_mask_range_pd_512, ptr @t_mask_range_pd_512_mem, ptr @t_mask_scalef_pd_128, ptr @t_mask_scalef_pd_128_mem, ptr @t_mask_scalef_pd_256, ptr @t_mask_scalef_pd_256_mem, ptr @t_mask_scalef_pd_512, ptr @t_mask_scalef_pd_512_mem, ptr @t_mask_fixupimm_pd_128, ptr @t_mask_fixupimm_pd_128_mem, ptr @t_maskz_fixupimm_pd_128, ptr @t_maskz_fixupimm_pd_128_mem, ptr @t_mask_fixupimm_pd_256, ptr @t_mask_fixupimm_pd_256_mem, ptr @t_maskz_fixupimm_pd_256, ptr @t_maskz_fixupimm_pd_256_mem, ptr @t_mask_fixupimm_pd_512, ptr @t_mask_fixupimm_pd_512_mem, ptr @t_maskz_fixupimm_pd_512, ptr @t_maskz_fixupimm_pd_512_mem, ptr @t_fpclass_pd_128, ptr @t_fpclass_pd_256, ptr @t_fpclass_pd_512, ptr @t_vfmaddsub_pd_512, ptr @t_vcvtps2ph_128, ptr @t_psllv_w_128, ptr @t_psrlv_w_128, ptr @t_psrav_w_128, ptr @t_psrav_q_128, ptr @t_dbpsadbw_128, ptr @t_psra_q_128, ptr @t_vcvtps2ph_256, ptr @t_psllv_w_256, ptr @t_psrlv_w_256, ptr @t_psrav_w_256, ptr @t_psrav_q_256, ptr @t_dbpsadbw_256, ptr @t_psra_q_256, ptr @t_vcvtps2ph_512, ptr @t_psllv_w_512, ptr @t_psrlv_w_512, ptr @t_psrav_w_512, ptr @t_psrav_q_512, ptr @t_pmulh_w_512, ptr @t_pmulhu_w_512, ptr @t_dbpsadbw_512, ptr @t_cut_scalef, ptr @t_cut_range, ptr @t_cut_dbpsadbw, ptr @t_cut_psllv, ptr @t_cut_pmulh, ptr @t_cut_psrav, ptr @t_cut_vfmaddsub, ptr @t_cut_fixupimm, ptr @t_cut_getexp, ptr @t_cut_fpclass_ps_512, ptr @t_cut_fpclass_pd_256]
@o_table = private constant [137 x ptr] [ptr @o_mask_rndscale_ps_128, ptr @o_mask_rndscale_ps_128_mem, ptr @o_mask_rndscale_ps_256, ptr @o_mask_rndscale_ps_256_mem, ptr @o_mask_rndscale_ps_512, ptr @o_mask_rndscale_ps_512_mem, ptr @o_mask_getexp_ps_128, ptr @o_mask_getexp_ps_128_mem, ptr @o_mask_getexp_ps_256, ptr @o_mask_getexp_ps_256_mem, ptr @o_mask_getexp_ps_512, ptr @o_mask_getexp_ps_512_mem, ptr @o_mask_getmant_ps_128, ptr @o_mask_getmant_ps_128_mem, ptr @o_mask_getmant_ps_256, ptr @o_mask_getmant_ps_256_mem, ptr @o_mask_getmant_ps_512, ptr @o_mask_getmant_ps_512_mem, ptr @o_mask_reduce_ps_128, ptr @o_mask_reduce_ps_128_mem, ptr @o_mask_reduce_ps_256, ptr @o_mask_reduce_ps_256_mem, ptr @o_mask_reduce_ps_512, ptr @o_mask_reduce_ps_512_mem, ptr @o_mask_range_ps_128, ptr @o_mask_range_ps_128_mem, ptr @o_mask_range_ps_256, ptr @o_mask_range_ps_256_mem, ptr @o_mask_range_ps_512, ptr @o_mask_range_ps_512_mem, ptr @o_mask_scalef_ps_128, ptr @o_mask_scalef_ps_128_mem, ptr @o_mask_scalef_ps_256, ptr @o_mask_scalef_ps_256_mem, ptr @o_mask_scalef_ps_512, ptr @o_mask_scalef_ps_512_mem, ptr @o_mask_fixupimm_ps_128, ptr @o_mask_fixupimm_ps_128_mem, ptr @o_maskz_fixupimm_ps_128, ptr @o_maskz_fixupimm_ps_128_mem, ptr @o_mask_fixupimm_ps_256, ptr @o_mask_fixupimm_ps_256_mem, ptr @o_maskz_fixupimm_ps_256, ptr @o_maskz_fixupimm_ps_256_mem, ptr @o_mask_fixupimm_ps_512, ptr @o_mask_fixupimm_ps_512_mem, ptr @o_maskz_fixupimm_ps_512, ptr @o_maskz_fixupimm_ps_512_mem, ptr @o_fpclass_ps_128, ptr @o_fpclass_ps_256, ptr @o_fpclass_ps_512, ptr @o_vfmaddsub_ps_512, ptr @o_mask_rndscale_pd_128, ptr @o_mask_rndscale_pd_128_mem, ptr @o_mask_rndscale_pd_256, ptr @o_mask_rndscale_pd_256_mem, ptr @o_mask_rndscale_pd_512, ptr @o_mask_rndscale_pd_512_mem, ptr @o_mask_getexp_pd_128, ptr @o_mask_getexp_pd_128_mem, ptr @o_mask_getexp_pd_256, ptr @o_mask_getexp_pd_256_mem, ptr @o_mask_getexp_pd_512, ptr @o_mask_getexp_pd_512_mem, ptr @o_mask_getmant_pd_128, ptr @o_mask_getmant_pd_128_mem, ptr @o_mask_getmant_pd_256, ptr @o_mask_getmant_pd_256_mem, ptr @o_mask_getmant_pd_512, ptr @o_mask_getmant_pd_512_mem, ptr @o_mask_reduce_pd_128, ptr @o_mask_reduce_pd_128_mem, ptr @o_mask_reduce_pd_256, ptr @o_mask_reduce_pd_256_mem, ptr @o_mask_reduce_pd_512, ptr @o_mask_reduce_pd_512_mem, ptr @o_mask_range_pd_128, ptr @o_mask_range_pd_128_mem, ptr @o_mask_range_pd_256, ptr @o_mask_range_pd_256_mem, ptr @o_mask_range_pd_512, ptr @o_mask_range_pd_512_mem, ptr @o_mask_scalef_pd_128, ptr @o_mask_scalef_pd_128_mem, ptr @o_mask_scalef_pd_256, ptr @o_mask_scalef_pd_256_mem, ptr @o_mask_scalef_pd_512, ptr @o_mask_scalef_pd_512_mem, ptr @o_mask_fixupimm_pd_128, ptr @o_mask_fixupimm_pd_128_mem, ptr @o_maskz_fixupimm_pd_128, ptr @o_maskz_fixupimm_pd_128_mem, ptr @o_mask_fixupimm_pd_256, ptr @o_mask_fixupimm_pd_256_mem, ptr @o_maskz_fixupimm_pd_256, ptr @o_maskz_fixupimm_pd_256_mem, ptr @o_mask_fixupimm_pd_512, ptr @o_mask_fixupimm_pd_512_mem, ptr @o_maskz_fixupimm_pd_512, ptr @o_maskz_fixupimm_pd_512_mem, ptr @o_fpclass_pd_128, ptr @o_fpclass_pd_256, ptr @o_fpclass_pd_512, ptr @o_vfmaddsub_pd_512, ptr @o_vcvtps2ph_128, ptr @o_psllv_w_128, ptr @o_psrlv_w_128, ptr @o_psrav_w_128, ptr @o_psrav_q_128, ptr @o_dbpsadbw_128, ptr @o_psra_q_128, ptr @o_vcvtps2ph_256, ptr @o_psllv_w_256, ptr @o_psrlv_w_256, ptr @o_psrav_w_256, ptr @o_psrav_q_256, ptr @o_dbpsadbw_256, ptr @o_psra_q_256, ptr @o_vcvtps2ph_512, ptr @o_psllv_w_512, ptr @o_psrlv_w_512, ptr @o_psrav_w_512, ptr @o_psrav_q_512, ptr @o_pmulh_w_512, ptr @o_pmulhu_w_512, ptr @o_dbpsadbw_512, ptr @o_cut_scalef, ptr @o_cut_range, ptr @o_cut_dbpsadbw, ptr @o_cut_psllv, ptr @o_cut_pmulh, ptr @o_cut_psrav, ptr @o_cut_vfmaddsub, ptr @o_cut_fixupimm, ptr @o_cut_getexp, ptr @o_cut_fpclass_ps_512, ptr @o_cut_fpclass_pd_256]
@names = private constant [137 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31, ptr @n32, ptr @n33, ptr @n34, ptr @n35, ptr @n36, ptr @n37, ptr @n38, ptr @n39, ptr @n40, ptr @n41, ptr @n42, ptr @n43, ptr @n44, ptr @n45, ptr @n46, ptr @n47, ptr @n48, ptr @n49, ptr @n50, ptr @n51, ptr @n52, ptr @n53, ptr @n54, ptr @n55, ptr @n56, ptr @n57, ptr @n58, ptr @n59, ptr @n60, ptr @n61, ptr @n62, ptr @n63, ptr @n64, ptr @n65, ptr @n66, ptr @n67, ptr @n68, ptr @n69, ptr @n70, ptr @n71, ptr @n72, ptr @n73, ptr @n74, ptr @n75, ptr @n76, ptr @n77, ptr @n78, ptr @n79, ptr @n80, ptr @n81, ptr @n82, ptr @n83, ptr @n84, ptr @n85, ptr @n86, ptr @n87, ptr @n88, ptr @n89, ptr @n90, ptr @n91, ptr @n92, ptr @n93, ptr @n94, ptr @n95, ptr @n96, ptr @n97, ptr @n98, ptr @n99, ptr @n100, ptr @n101, ptr @n102, ptr @n103, ptr @n104, ptr @n105, ptr @n106, ptr @n107, ptr @n108, ptr @n109, ptr @n110, ptr @n111, ptr @n112, ptr @n113, ptr @n114, ptr @n115, ptr @n116, ptr @n117, ptr @n118, ptr @n119, ptr @n120, ptr @n121, ptr @n122, ptr @n123, ptr @n124, ptr @n125, ptr @n126, ptr @n127, ptr @n128, ptr @n129, ptr @n130, ptr @n131, ptr @n132, ptr @n133, ptr @n134, ptr @n135, ptr @n136]
@in = internal global [2048 x i8] zeroinitializer, align 64
@ours = internal global [2048 x i8] zeroinitializer, align 64
@oracle = internal global [2048 x i8] zeroinitializer, align 64
@floats = private constant [8 x float] [float 0.0, float -0.0, float 1.0, float -1.0, float 0x7FF0000000000000, float 0xFFF0000000000000, float 0x7FF8000000000000, float 2.0]
@doubles = private constant [8 x double] [double 0.0, double -0.0, double 1.0, double -1.0, double 0x7FF0000000000000, double 0xFFF0000000000000, double 0x7FF8000000000000, double 2.0]

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

declare void @t_mask_rndscale_ps_128(ptr, ptr)
declare void @t_mask_rndscale_ps_128_mem(ptr, ptr)
declare void @t_mask_rndscale_ps_256(ptr, ptr)
declare void @t_mask_rndscale_ps_256_mem(ptr, ptr)
declare void @t_mask_rndscale_ps_512(ptr, ptr)
declare void @t_mask_rndscale_ps_512_mem(ptr, ptr)
declare void @t_mask_getexp_ps_128(ptr, ptr)
declare void @t_mask_getexp_ps_128_mem(ptr, ptr)
declare void @t_mask_getexp_ps_256(ptr, ptr)
declare void @t_mask_getexp_ps_256_mem(ptr, ptr)
declare void @t_mask_getexp_ps_512(ptr, ptr)
declare void @t_mask_getexp_ps_512_mem(ptr, ptr)
declare void @t_mask_getmant_ps_128(ptr, ptr)
declare void @t_mask_getmant_ps_128_mem(ptr, ptr)
declare void @t_mask_getmant_ps_256(ptr, ptr)
declare void @t_mask_getmant_ps_256_mem(ptr, ptr)
declare void @t_mask_getmant_ps_512(ptr, ptr)
declare void @t_mask_getmant_ps_512_mem(ptr, ptr)
declare void @t_mask_reduce_ps_128(ptr, ptr)
declare void @t_mask_reduce_ps_128_mem(ptr, ptr)
declare void @t_mask_reduce_ps_256(ptr, ptr)
declare void @t_mask_reduce_ps_256_mem(ptr, ptr)
declare void @t_mask_reduce_ps_512(ptr, ptr)
declare void @t_mask_reduce_ps_512_mem(ptr, ptr)
declare void @t_mask_range_ps_128(ptr, ptr)
declare void @t_mask_range_ps_128_mem(ptr, ptr)
declare void @t_mask_range_ps_256(ptr, ptr)
declare void @t_mask_range_ps_256_mem(ptr, ptr)
declare void @t_mask_range_ps_512(ptr, ptr)
declare void @t_mask_range_ps_512_mem(ptr, ptr)
declare void @t_mask_scalef_ps_128(ptr, ptr)
declare void @t_mask_scalef_ps_128_mem(ptr, ptr)
declare void @t_mask_scalef_ps_256(ptr, ptr)
declare void @t_mask_scalef_ps_256_mem(ptr, ptr)
declare void @t_mask_scalef_ps_512(ptr, ptr)
declare void @t_mask_scalef_ps_512_mem(ptr, ptr)
declare void @t_mask_fixupimm_ps_128(ptr, ptr)
declare void @t_mask_fixupimm_ps_128_mem(ptr, ptr)
declare void @t_maskz_fixupimm_ps_128(ptr, ptr)
declare void @t_maskz_fixupimm_ps_128_mem(ptr, ptr)
declare void @t_mask_fixupimm_ps_256(ptr, ptr)
declare void @t_mask_fixupimm_ps_256_mem(ptr, ptr)
declare void @t_maskz_fixupimm_ps_256(ptr, ptr)
declare void @t_maskz_fixupimm_ps_256_mem(ptr, ptr)
declare void @t_mask_fixupimm_ps_512(ptr, ptr)
declare void @t_mask_fixupimm_ps_512_mem(ptr, ptr)
declare void @t_maskz_fixupimm_ps_512(ptr, ptr)
declare void @t_maskz_fixupimm_ps_512_mem(ptr, ptr)
declare void @t_fpclass_ps_128(ptr, ptr)
declare void @t_fpclass_ps_256(ptr, ptr)
declare void @t_fpclass_ps_512(ptr, ptr)
declare void @t_vfmaddsub_ps_512(ptr, ptr)
declare void @t_mask_rndscale_pd_128(ptr, ptr)
declare void @t_mask_rndscale_pd_128_mem(ptr, ptr)
declare void @t_mask_rndscale_pd_256(ptr, ptr)
declare void @t_mask_rndscale_pd_256_mem(ptr, ptr)
declare void @t_mask_rndscale_pd_512(ptr, ptr)
declare void @t_mask_rndscale_pd_512_mem(ptr, ptr)
declare void @t_mask_getexp_pd_128(ptr, ptr)
declare void @t_mask_getexp_pd_128_mem(ptr, ptr)
declare void @t_mask_getexp_pd_256(ptr, ptr)
declare void @t_mask_getexp_pd_256_mem(ptr, ptr)
declare void @t_mask_getexp_pd_512(ptr, ptr)
declare void @t_mask_getexp_pd_512_mem(ptr, ptr)
declare void @t_mask_getmant_pd_128(ptr, ptr)
declare void @t_mask_getmant_pd_128_mem(ptr, ptr)
declare void @t_mask_getmant_pd_256(ptr, ptr)
declare void @t_mask_getmant_pd_256_mem(ptr, ptr)
declare void @t_mask_getmant_pd_512(ptr, ptr)
declare void @t_mask_getmant_pd_512_mem(ptr, ptr)
declare void @t_mask_reduce_pd_128(ptr, ptr)
declare void @t_mask_reduce_pd_128_mem(ptr, ptr)
declare void @t_mask_reduce_pd_256(ptr, ptr)
declare void @t_mask_reduce_pd_256_mem(ptr, ptr)
declare void @t_mask_reduce_pd_512(ptr, ptr)
declare void @t_mask_reduce_pd_512_mem(ptr, ptr)
declare void @t_mask_range_pd_128(ptr, ptr)
declare void @t_mask_range_pd_128_mem(ptr, ptr)
declare void @t_mask_range_pd_256(ptr, ptr)
declare void @t_mask_range_pd_256_mem(ptr, ptr)
declare void @t_mask_range_pd_512(ptr, ptr)
declare void @t_mask_range_pd_512_mem(ptr, ptr)
declare void @t_mask_scalef_pd_128(ptr, ptr)
declare void @t_mask_scalef_pd_128_mem(ptr, ptr)
declare void @t_mask_scalef_pd_256(ptr, ptr)
declare void @t_mask_scalef_pd_256_mem(ptr, ptr)
declare void @t_mask_scalef_pd_512(ptr, ptr)
declare void @t_mask_scalef_pd_512_mem(ptr, ptr)
declare void @t_mask_fixupimm_pd_128(ptr, ptr)
declare void @t_mask_fixupimm_pd_128_mem(ptr, ptr)
declare void @t_maskz_fixupimm_pd_128(ptr, ptr)
declare void @t_maskz_fixupimm_pd_128_mem(ptr, ptr)
declare void @t_mask_fixupimm_pd_256(ptr, ptr)
declare void @t_mask_fixupimm_pd_256_mem(ptr, ptr)
declare void @t_maskz_fixupimm_pd_256(ptr, ptr)
declare void @t_maskz_fixupimm_pd_256_mem(ptr, ptr)
declare void @t_mask_fixupimm_pd_512(ptr, ptr)
declare void @t_mask_fixupimm_pd_512_mem(ptr, ptr)
declare void @t_maskz_fixupimm_pd_512(ptr, ptr)
declare void @t_maskz_fixupimm_pd_512_mem(ptr, ptr)
declare void @t_fpclass_pd_128(ptr, ptr)
declare void @t_fpclass_pd_256(ptr, ptr)
declare void @t_fpclass_pd_512(ptr, ptr)
declare void @t_vfmaddsub_pd_512(ptr, ptr)
declare void @t_vcvtps2ph_128(ptr, ptr)
declare void @t_psllv_w_128(ptr, ptr)
declare void @t_psrlv_w_128(ptr, ptr)
declare void @t_psrav_w_128(ptr, ptr)
declare void @t_psrav_q_128(ptr, ptr)
declare void @t_dbpsadbw_128(ptr, ptr)
declare void @t_psra_q_128(ptr, ptr)
declare void @t_vcvtps2ph_256(ptr, ptr)
declare void @t_psllv_w_256(ptr, ptr)
declare void @t_psrlv_w_256(ptr, ptr)
declare void @t_psrav_w_256(ptr, ptr)
declare void @t_psrav_q_256(ptr, ptr)
declare void @t_dbpsadbw_256(ptr, ptr)
declare void @t_psra_q_256(ptr, ptr)
declare void @t_vcvtps2ph_512(ptr, ptr)
declare void @t_psllv_w_512(ptr, ptr)
declare void @t_psrlv_w_512(ptr, ptr)
declare void @t_psrav_w_512(ptr, ptr)
declare void @t_psrav_q_512(ptr, ptr)
declare void @t_pmulh_w_512(ptr, ptr)
declare void @t_pmulhu_w_512(ptr, ptr)
declare void @t_dbpsadbw_512(ptr, ptr)
declare void @t_cut_scalef(ptr, ptr)
declare void @t_cut_range(ptr, ptr)
declare void @t_cut_dbpsadbw(ptr, ptr)
declare void @t_cut_psllv(ptr, ptr)
declare void @t_cut_pmulh(ptr, ptr)
declare void @t_cut_psrav(ptr, ptr)
declare void @t_cut_vfmaddsub(ptr, ptr)
declare void @t_cut_fixupimm(ptr, ptr)
declare void @t_cut_getexp(ptr, ptr)
declare void @t_cut_fpclass_ps_512(ptr, ptr)
declare void @t_cut_fpclass_pd_256(ptr, ptr)
declare void @o_mask_rndscale_ps_128(ptr, ptr)
declare void @o_mask_rndscale_ps_128_mem(ptr, ptr)
declare void @o_mask_rndscale_ps_256(ptr, ptr)
declare void @o_mask_rndscale_ps_256_mem(ptr, ptr)
declare void @o_mask_rndscale_ps_512(ptr, ptr)
declare void @o_mask_rndscale_ps_512_mem(ptr, ptr)
declare void @o_mask_getexp_ps_128(ptr, ptr)
declare void @o_mask_getexp_ps_128_mem(ptr, ptr)
declare void @o_mask_getexp_ps_256(ptr, ptr)
declare void @o_mask_getexp_ps_256_mem(ptr, ptr)
declare void @o_mask_getexp_ps_512(ptr, ptr)
declare void @o_mask_getexp_ps_512_mem(ptr, ptr)
declare void @o_mask_getmant_ps_128(ptr, ptr)
declare void @o_mask_getmant_ps_128_mem(ptr, ptr)
declare void @o_mask_getmant_ps_256(ptr, ptr)
declare void @o_mask_getmant_ps_256_mem(ptr, ptr)
declare void @o_mask_getmant_ps_512(ptr, ptr)
declare void @o_mask_getmant_ps_512_mem(ptr, ptr)
declare void @o_mask_reduce_ps_128(ptr, ptr)
declare void @o_mask_reduce_ps_128_mem(ptr, ptr)
declare void @o_mask_reduce_ps_256(ptr, ptr)
declare void @o_mask_reduce_ps_256_mem(ptr, ptr)
declare void @o_mask_reduce_ps_512(ptr, ptr)
declare void @o_mask_reduce_ps_512_mem(ptr, ptr)
declare void @o_mask_range_ps_128(ptr, ptr)
declare void @o_mask_range_ps_128_mem(ptr, ptr)
declare void @o_mask_range_ps_256(ptr, ptr)
declare void @o_mask_range_ps_256_mem(ptr, ptr)
declare void @o_mask_range_ps_512(ptr, ptr)
declare void @o_mask_range_ps_512_mem(ptr, ptr)
declare void @o_mask_scalef_ps_128(ptr, ptr)
declare void @o_mask_scalef_ps_128_mem(ptr, ptr)
declare void @o_mask_scalef_ps_256(ptr, ptr)
declare void @o_mask_scalef_ps_256_mem(ptr, ptr)
declare void @o_mask_scalef_ps_512(ptr, ptr)
declare void @o_mask_scalef_ps_512_mem(ptr, ptr)
declare void @o_mask_fixupimm_ps_128(ptr, ptr)
declare void @o_mask_fixupimm_ps_128_mem(ptr, ptr)
declare void @o_maskz_fixupimm_ps_128(ptr, ptr)
declare void @o_maskz_fixupimm_ps_128_mem(ptr, ptr)
declare void @o_mask_fixupimm_ps_256(ptr, ptr)
declare void @o_mask_fixupimm_ps_256_mem(ptr, ptr)
declare void @o_maskz_fixupimm_ps_256(ptr, ptr)
declare void @o_maskz_fixupimm_ps_256_mem(ptr, ptr)
declare void @o_mask_fixupimm_ps_512(ptr, ptr)
declare void @o_mask_fixupimm_ps_512_mem(ptr, ptr)
declare void @o_maskz_fixupimm_ps_512(ptr, ptr)
declare void @o_maskz_fixupimm_ps_512_mem(ptr, ptr)
declare void @o_fpclass_ps_128(ptr, ptr)
declare void @o_fpclass_ps_256(ptr, ptr)
declare void @o_fpclass_ps_512(ptr, ptr)
declare void @o_vfmaddsub_ps_512(ptr, ptr)
declare void @o_mask_rndscale_pd_128(ptr, ptr)
declare void @o_mask_rndscale_pd_128_mem(ptr, ptr)
declare void @o_mask_rndscale_pd_256(ptr, ptr)
declare void @o_mask_rndscale_pd_256_mem(ptr, ptr)
declare void @o_mask_rndscale_pd_512(ptr, ptr)
declare void @o_mask_rndscale_pd_512_mem(ptr, ptr)
declare void @o_mask_getexp_pd_128(ptr, ptr)
declare void @o_mask_getexp_pd_128_mem(ptr, ptr)
declare void @o_mask_getexp_pd_256(ptr, ptr)
declare void @o_mask_getexp_pd_256_mem(ptr, ptr)
declare void @o_mask_getexp_pd_512(ptr, ptr)
declare void @o_mask_getexp_pd_512_mem(ptr, ptr)
declare void @o_mask_getmant_pd_128(ptr, ptr)
declare void @o_mask_getmant_pd_128_mem(ptr, ptr)
declare void @o_mask_getmant_pd_256(ptr, ptr)
declare void @o_mask_getmant_pd_256_mem(ptr, ptr)
declare void @o_mask_getmant_pd_512(ptr, ptr)
declare void @o_mask_getmant_pd_512_mem(ptr, ptr)
declare void @o_mask_reduce_pd_128(ptr, ptr)
declare void @o_mask_reduce_pd_128_mem(ptr, ptr)
declare void @o_mask_reduce_pd_256(ptr, ptr)
declare void @o_mask_reduce_pd_256_mem(ptr, ptr)
declare void @o_mask_reduce_pd_512(ptr, ptr)
declare void @o_mask_reduce_pd_512_mem(ptr, ptr)
declare void @o_mask_range_pd_128(ptr, ptr)
declare void @o_mask_range_pd_128_mem(ptr, ptr)
declare void @o_mask_range_pd_256(ptr, ptr)
declare void @o_mask_range_pd_256_mem(ptr, ptr)
declare void @o_mask_range_pd_512(ptr, ptr)
declare void @o_mask_range_pd_512_mem(ptr, ptr)
declare void @o_mask_scalef_pd_128(ptr, ptr)
declare void @o_mask_scalef_pd_128_mem(ptr, ptr)
declare void @o_mask_scalef_pd_256(ptr, ptr)
declare void @o_mask_scalef_pd_256_mem(ptr, ptr)
declare void @o_mask_scalef_pd_512(ptr, ptr)
declare void @o_mask_scalef_pd_512_mem(ptr, ptr)
declare void @o_mask_fixupimm_pd_128(ptr, ptr)
declare void @o_mask_fixupimm_pd_128_mem(ptr, ptr)
declare void @o_maskz_fixupimm_pd_128(ptr, ptr)
declare void @o_maskz_fixupimm_pd_128_mem(ptr, ptr)
declare void @o_mask_fixupimm_pd_256(ptr, ptr)
declare void @o_mask_fixupimm_pd_256_mem(ptr, ptr)
declare void @o_maskz_fixupimm_pd_256(ptr, ptr)
declare void @o_maskz_fixupimm_pd_256_mem(ptr, ptr)
declare void @o_mask_fixupimm_pd_512(ptr, ptr)
declare void @o_mask_fixupimm_pd_512_mem(ptr, ptr)
declare void @o_maskz_fixupimm_pd_512(ptr, ptr)
declare void @o_maskz_fixupimm_pd_512_mem(ptr, ptr)
declare void @o_fpclass_pd_128(ptr, ptr)
declare void @o_fpclass_pd_256(ptr, ptr)
declare void @o_fpclass_pd_512(ptr, ptr)
declare void @o_vfmaddsub_pd_512(ptr, ptr)
declare void @o_vcvtps2ph_128(ptr, ptr)
declare void @o_psllv_w_128(ptr, ptr)
declare void @o_psrlv_w_128(ptr, ptr)
declare void @o_psrav_w_128(ptr, ptr)
declare void @o_psrav_q_128(ptr, ptr)
declare void @o_dbpsadbw_128(ptr, ptr)
declare void @o_psra_q_128(ptr, ptr)
declare void @o_vcvtps2ph_256(ptr, ptr)
declare void @o_psllv_w_256(ptr, ptr)
declare void @o_psrlv_w_256(ptr, ptr)
declare void @o_psrav_w_256(ptr, ptr)
declare void @o_psrav_q_256(ptr, ptr)
declare void @o_dbpsadbw_256(ptr, ptr)
declare void @o_psra_q_256(ptr, ptr)
declare void @o_vcvtps2ph_512(ptr, ptr)
declare void @o_psllv_w_512(ptr, ptr)
declare void @o_psrlv_w_512(ptr, ptr)
declare void @o_psrav_w_512(ptr, ptr)
declare void @o_psrav_q_512(ptr, ptr)
declare void @o_pmulh_w_512(ptr, ptr)
declare void @o_pmulhu_w_512(ptr, ptr)
declare void @o_dbpsadbw_512(ptr, ptr)
declare void @o_cut_scalef(ptr, ptr)
declare void @o_cut_range(ptr, ptr)
declare void @o_cut_dbpsadbw(ptr, ptr)
declare void @o_cut_psllv(ptr, ptr)
declare void @o_cut_pmulh(ptr, ptr)
declare void @o_cut_psrav(ptr, ptr)
declare void @o_cut_vfmaddsub(ptr, ptr)
declare void @o_cut_fixupimm(ptr, ptr)
declare void @o_cut_getexp(ptr, ptr)
declare void @o_cut_fpclass_ps_512(ptr, ptr)
declare void @o_cut_fpclass_pd_256(ptr, ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

; Random bits, every other round small numbers of either sign, where
; saturating truncations do not all saturate. From byte 1024, eight floats or
; doubles that compare in every way.
define internal i64 @fill(i64 %seed, i64 %round) {
entry:
  %odd = trunc i64 %round to i1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ %seed, %entry ], [ %s.next, %loop ]
  %s.1 = mul i64 %s, 6364136223846793005
  %s.next = add i64 %s.1, 1442695040888963407
  %high = lshr i64 %s.next, 29
  %bits = xor i64 %high, %s.next
  %small = ashr i64 %s.next, 56
  %kind = and i64 %i, 3
  %wide = icmp eq i64 %kind, 0
  %dword = and i64 %small, 4294967295
  %pair = mul i64 %dword, 4294967297
  %lane = select i1 %wide, i64 %small, i64 %pair
  %word = select i1 %odd, i64 %lane, i64 %bits
  %p = getelementptr i64, ptr @in, i64 %i
  store i64 %word, ptr %p
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 256
  br i1 %more, label %loop, label %special
special:
  %j = phi i64 [ 0, %loop ], [ %j.next, %next ]
  %t = phi i64 [ %s.next, %loop ], [ %t.next, %next ]
  %t.1 = mul i64 %t, 6364136223846793005
  %t.next = add i64 %t.1, 1442695040888963407
  %pick = lshr i64 %t.next, 61
  %f.p = getelementptr float, ptr @floats, i64 %pick
  %f = load float, ptr %f.p
  %d.p = getelementptr double, ptr @doubles, i64 %pick
  %d = load double, ptr %d.p
  %to = getelementptr i8, ptr @in, i64 1024
  %to.f = getelementptr float, ptr %to, i64 %j
  %to.d = getelementptr double, ptr %to, i64 %j
  %half = icmp ult i64 %j, 16
  %doubles = and i1 %odd, %half
  br i1 %odd, label %double, label %float
double:
  br i1 %doubles, label %double.store, label %next
double.store:
  store double %d, ptr %to.d
  br label %next
float:
  store float %f, ptr %to.f
  br label %next
next:
  %j.next = add i64 %j, 1
  %again = icmp ult i64 %j.next, 32
  br i1 %again, label %special, label %done
done:
  ret i64 %t.next
}

define i32 @main() {
entry:
  br label %function
function:
  %k = phi i64 [ 0, %entry ], [ %k.next, %reported ]
  %seed = phi i64 [ 88172645463325252, %entry ], [ %seed.next, %reported ]
  %failures = phi i32 [ 0, %entry ], [ %failures.next, %reported ]
  %t.p = getelementptr ptr, ptr @t_table, i64 %k
  %t = load ptr, ptr %t.p
  %o.p = getelementptr ptr, ptr @o_table, i64 %k
  %o = load ptr, ptr %o.p
  %n.p = getelementptr ptr, ptr @names, i64 %k
  %n = load ptr, ptr %n.p
  br label %round
round:
  %r = phi i64 [ 0, %function ], [ %r.next, %round ]
  %s = phi i64 [ %seed, %function ], [ %seed.next, %round ]
  %wrong = phi i32 [ 0, %function ], [ %wrong.next, %round ]
  %seed.next = call i64 @fill(i64 %s, i64 %r)
  call void @llvm.memset.p0.i64(ptr @ours, i8 90, i64 2048, i1 false)
  call void @llvm.memset.p0.i64(ptr @oracle, i8 90, i64 2048, i1 false)
  call void %t(ptr @in, ptr @ours)
  call void %o(ptr @in, ptr @oracle)
  %differ = call i32 @memcmp(ptr @ours, ptr @oracle, i64 2048)
  %wrong.next = or i32 %wrong, %differ
  %r.next = add i64 %r, 1
  %more = icmp ult i64 %r.next, 64
  br i1 %more, label %round, label %reported
reported:
  %bad = icmp ne i32 %wrong.next, 0
  %one = call i32 @check(i1 %bad, ptr %n)
  %failures.next = add i32 %failures, %one
  %k.next = add i64 %k, 1
  %last = icmp eq i64 %k.next, 137
  br i1 %last, label %done, label %function
done:
  ret i32 %failures.next
}
