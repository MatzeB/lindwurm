target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"


@n0 = private unnamed_addr constant [12 x i8] c"pmov_qb_128\00"
@n1 = private unnamed_addr constant [12 x i8] c"pmov_qb_256\00"
@n2 = private unnamed_addr constant [12 x i8] c"pmov_qb_512\00"
@n3 = private unnamed_addr constant [12 x i8] c"pmov_qw_128\00"
@n4 = private unnamed_addr constant [12 x i8] c"pmov_qw_256\00"
@n5 = private unnamed_addr constant [12 x i8] c"pmov_qw_512\00"
@n6 = private unnamed_addr constant [12 x i8] c"pmov_qd_128\00"
@n7 = private unnamed_addr constant [12 x i8] c"pmov_qd_256\00"
@n8 = private unnamed_addr constant [12 x i8] c"pmov_qd_512\00"
@n9 = private unnamed_addr constant [12 x i8] c"pmov_db_128\00"
@n10 = private unnamed_addr constant [12 x i8] c"pmov_db_256\00"
@n11 = private unnamed_addr constant [12 x i8] c"pmov_db_512\00"
@n12 = private unnamed_addr constant [12 x i8] c"pmov_dw_128\00"
@n13 = private unnamed_addr constant [12 x i8] c"pmov_dw_256\00"
@n14 = private unnamed_addr constant [12 x i8] c"pmov_dw_512\00"
@n15 = private unnamed_addr constant [12 x i8] c"pmov_wb_128\00"
@n16 = private unnamed_addr constant [12 x i8] c"pmov_wb_256\00"
@n17 = private unnamed_addr constant [12 x i8] c"pmov_wb_512\00"
@n18 = private unnamed_addr constant [13 x i8] c"pmovs_qb_128\00"
@n19 = private unnamed_addr constant [13 x i8] c"pmovs_qb_256\00"
@n20 = private unnamed_addr constant [13 x i8] c"pmovs_qb_512\00"
@n21 = private unnamed_addr constant [13 x i8] c"pmovs_qw_128\00"
@n22 = private unnamed_addr constant [13 x i8] c"pmovs_qw_256\00"
@n23 = private unnamed_addr constant [13 x i8] c"pmovs_qw_512\00"
@n24 = private unnamed_addr constant [13 x i8] c"pmovs_qd_128\00"
@n25 = private unnamed_addr constant [13 x i8] c"pmovs_qd_256\00"
@n26 = private unnamed_addr constant [13 x i8] c"pmovs_qd_512\00"
@n27 = private unnamed_addr constant [13 x i8] c"pmovs_db_128\00"
@n28 = private unnamed_addr constant [13 x i8] c"pmovs_db_256\00"
@n29 = private unnamed_addr constant [13 x i8] c"pmovs_db_512\00"
@n30 = private unnamed_addr constant [13 x i8] c"pmovs_dw_128\00"
@n31 = private unnamed_addr constant [13 x i8] c"pmovs_dw_256\00"
@n32 = private unnamed_addr constant [13 x i8] c"pmovs_dw_512\00"
@n33 = private unnamed_addr constant [13 x i8] c"pmovs_wb_128\00"
@n34 = private unnamed_addr constant [13 x i8] c"pmovs_wb_256\00"
@n35 = private unnamed_addr constant [13 x i8] c"pmovs_wb_512\00"
@n36 = private unnamed_addr constant [14 x i8] c"pmovus_qb_128\00"
@n37 = private unnamed_addr constant [14 x i8] c"pmovus_qb_256\00"
@n38 = private unnamed_addr constant [14 x i8] c"pmovus_qb_512\00"
@n39 = private unnamed_addr constant [14 x i8] c"pmovus_qw_128\00"
@n40 = private unnamed_addr constant [14 x i8] c"pmovus_qw_256\00"
@n41 = private unnamed_addr constant [14 x i8] c"pmovus_qw_512\00"
@n42 = private unnamed_addr constant [14 x i8] c"pmovus_qd_128\00"
@n43 = private unnamed_addr constant [14 x i8] c"pmovus_qd_256\00"
@n44 = private unnamed_addr constant [14 x i8] c"pmovus_qd_512\00"
@n45 = private unnamed_addr constant [14 x i8] c"pmovus_db_128\00"
@n46 = private unnamed_addr constant [14 x i8] c"pmovus_db_256\00"
@n47 = private unnamed_addr constant [14 x i8] c"pmovus_db_512\00"
@n48 = private unnamed_addr constant [14 x i8] c"pmovus_dw_128\00"
@n49 = private unnamed_addr constant [14 x i8] c"pmovus_dw_256\00"
@n50 = private unnamed_addr constant [14 x i8] c"pmovus_dw_512\00"
@n51 = private unnamed_addr constant [14 x i8] c"pmovus_wb_128\00"
@n52 = private unnamed_addr constant [14 x i8] c"pmovus_wb_256\00"
@n53 = private unnamed_addr constant [14 x i8] c"pmovus_wb_512\00"
@n54 = private unnamed_addr constant [12 x i8] c"scatter_dps\00"
@n55 = private unnamed_addr constant [12 x i8] c"scatter_dpi\00"
@n56 = private unnamed_addr constant [12 x i8] c"scatter_dpd\00"
@n57 = private unnamed_addr constant [12 x i8] c"scatter_dpq\00"
@n58 = private unnamed_addr constant [12 x i8] c"scatter_qps\00"
@n59 = private unnamed_addr constant [12 x i8] c"scatter_qpi\00"
@n60 = private unnamed_addr constant [12 x i8] c"scatter_qpd\00"
@n61 = private unnamed_addr constant [12 x i8] c"scatter_qpq\00"
@n62 = private unnamed_addr constant [15 x i8] c"scattersiv4_sf\00"
@n63 = private unnamed_addr constant [15 x i8] c"gather3siv4_sf\00"
@n64 = private unnamed_addr constant [15 x i8] c"scattersiv8_sf\00"
@n65 = private unnamed_addr constant [15 x i8] c"gather3siv8_sf\00"
@n66 = private unnamed_addr constant [15 x i8] c"scattersiv4_si\00"
@n67 = private unnamed_addr constant [15 x i8] c"gather3siv4_si\00"
@n68 = private unnamed_addr constant [15 x i8] c"scattersiv8_si\00"
@n69 = private unnamed_addr constant [15 x i8] c"gather3siv8_si\00"
@n70 = private unnamed_addr constant [15 x i8] c"scattersiv2_df\00"
@n71 = private unnamed_addr constant [15 x i8] c"gather3siv2_df\00"
@n72 = private unnamed_addr constant [15 x i8] c"scattersiv4_df\00"
@n73 = private unnamed_addr constant [15 x i8] c"gather3siv4_df\00"
@n74 = private unnamed_addr constant [15 x i8] c"scattersiv2_di\00"
@n75 = private unnamed_addr constant [15 x i8] c"gather3siv2_di\00"
@n76 = private unnamed_addr constant [15 x i8] c"scattersiv4_di\00"
@n77 = private unnamed_addr constant [15 x i8] c"gather3siv4_di\00"
@n78 = private unnamed_addr constant [15 x i8] c"scatterdiv4_sf\00"
@n79 = private unnamed_addr constant [15 x i8] c"gather3div4_sf\00"
@n80 = private unnamed_addr constant [15 x i8] c"scatterdiv8_sf\00"
@n81 = private unnamed_addr constant [15 x i8] c"gather3div8_sf\00"
@n82 = private unnamed_addr constant [15 x i8] c"scatterdiv4_si\00"
@n83 = private unnamed_addr constant [15 x i8] c"gather3div4_si\00"
@n84 = private unnamed_addr constant [15 x i8] c"scatterdiv8_si\00"
@n85 = private unnamed_addr constant [15 x i8] c"gather3div8_si\00"
@n86 = private unnamed_addr constant [15 x i8] c"scatterdiv2_df\00"
@n87 = private unnamed_addr constant [15 x i8] c"gather3div2_df\00"
@n88 = private unnamed_addr constant [15 x i8] c"scatterdiv4_df\00"
@n89 = private unnamed_addr constant [15 x i8] c"gather3div4_df\00"
@n90 = private unnamed_addr constant [15 x i8] c"scatterdiv2_di\00"
@n91 = private unnamed_addr constant [15 x i8] c"gather3div2_di\00"
@n92 = private unnamed_addr constant [15 x i8] c"scatterdiv4_di\00"
@n93 = private unnamed_addr constant [15 x i8] c"gather3div4_di\00"
@n94 = private unnamed_addr constant [14 x i8] c"gf2p8mulb_128\00"
@n95 = private unnamed_addr constant [18 x i8] c"gf2p8affineqb_128\00"
@n96 = private unnamed_addr constant [21 x i8] c"gf2p8affineinvqb_128\00"
@n97 = private unnamed_addr constant [14 x i8] c"gf2p8mulb_256\00"
@n98 = private unnamed_addr constant [18 x i8] c"gf2p8affineqb_256\00"
@n99 = private unnamed_addr constant [21 x i8] c"gf2p8affineinvqb_256\00"
@n100 = private unnamed_addr constant [14 x i8] c"gf2p8mulb_512\00"
@n101 = private unnamed_addr constant [18 x i8] c"gf2p8affineqb_512\00"
@n102 = private unnamed_addr constant [21 x i8] c"gf2p8affineinvqb_512\00"
@n103 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_0\00"
@n104 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_1\00"
@n105 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_2\00"
@n106 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_3\00"
@n107 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_4\00"
@n108 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_5\00"
@n109 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_6\00"
@n110 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_7\00"
@n111 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_8\00"
@n112 = private unnamed_addr constant [17 x i8] c"avx_cmp_ps_256_9\00"
@n113 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_10\00"
@n114 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_11\00"
@n115 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_12\00"
@n116 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_13\00"
@n117 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_14\00"
@n118 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_15\00"
@n119 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_16\00"
@n120 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_17\00"
@n121 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_18\00"
@n122 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_19\00"
@n123 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_20\00"
@n124 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_21\00"
@n125 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_22\00"
@n126 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_23\00"
@n127 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_24\00"
@n128 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_25\00"
@n129 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_26\00"
@n130 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_27\00"
@n131 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_28\00"
@n132 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_29\00"
@n133 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_30\00"
@n134 = private unnamed_addr constant [18 x i8] c"avx_cmp_ps_256_31\00"
@n135 = private unnamed_addr constant [17 x i8] c"avx_cmp_pd_256_0\00"
@n136 = private unnamed_addr constant [17 x i8] c"avx_cmp_pd_256_5\00"
@n137 = private unnamed_addr constant [17 x i8] c"avx_cmp_pd_256_9\00"
@n138 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_11\00"
@n139 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_14\00"
@n140 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_15\00"
@n141 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_20\00"
@n142 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_27\00"
@n143 = private unnamed_addr constant [18 x i8] c"avx_cmp_pd_256_31\00"
@n144 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_0\00"
@n145 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_1\00"
@n146 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_2\00"
@n147 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_3\00"
@n148 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_4\00"
@n149 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_5\00"
@n150 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_6\00"
@n151 = private unnamed_addr constant [13 x i8] c"sse_cmp_ps_7\00"
@n152 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_0\00"
@n153 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_1\00"
@n154 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_2\00"
@n155 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_3\00"
@n156 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_4\00"
@n157 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_5\00"
@n158 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_6\00"
@n159 = private unnamed_addr constant [14 x i8] c"sse2_cmp_pd_7\00"
@n160 = private unnamed_addr constant [12 x i8] c"scmp_16x8_8\00"
@n161 = private unnamed_addr constant [17 x i8] c"scmp_16x8_8_avx2\00"
@n162 = private unnamed_addr constant [13 x i8] c"scmp_8x16_16\00"
@n163 = private unnamed_addr constant [18 x i8] c"scmp_8x16_16_avx2\00"
@n164 = private unnamed_addr constant [13 x i8] c"scmp_4x32_32\00"
@n165 = private unnamed_addr constant [18 x i8] c"scmp_4x32_32_avx2\00"
@n166 = private unnamed_addr constant [13 x i8] c"scmp_2x64_64\00"
@n167 = private unnamed_addr constant [18 x i8] c"scmp_2x64_64_avx2\00"
@n168 = private unnamed_addr constant [12 x i8] c"scmp_8x8_32\00"
@n169 = private unnamed_addr constant [17 x i8] c"scmp_8x8_32_avx2\00"
@n170 = private unnamed_addr constant [12 x i8] c"scmp_4x64_8\00"
@n171 = private unnamed_addr constant [17 x i8] c"scmp_4x64_8_avx2\00"
@n172 = private unnamed_addr constant [13 x i8] c"scmp_8x32_16\00"
@n173 = private unnamed_addr constant [18 x i8] c"scmp_8x32_16_avx2\00"
@n174 = private unnamed_addr constant [12 x i8] c"scmp_32x8_8\00"
@n175 = private unnamed_addr constant [17 x i8] c"scmp_32x8_8_avx2\00"
@n176 = private unnamed_addr constant [13 x i8] c"scmp_16x32_8\00"
@n177 = private unnamed_addr constant [18 x i8] c"scmp_16x32_8_avx2\00"
@n178 = private unnamed_addr constant [13 x i8] c"scmp_8x64_64\00"
@n179 = private unnamed_addr constant [18 x i8] c"scmp_8x64_64_avx2\00"
@n180 = private unnamed_addr constant [12 x i8] c"scmp_4x32_2\00"
@n181 = private unnamed_addr constant [17 x i8] c"scmp_4x32_2_avx2\00"
@n182 = private unnamed_addr constant [12 x i8] c"ucmp_16x8_8\00"
@n183 = private unnamed_addr constant [17 x i8] c"ucmp_16x8_8_avx2\00"
@n184 = private unnamed_addr constant [13 x i8] c"ucmp_8x16_16\00"
@n185 = private unnamed_addr constant [18 x i8] c"ucmp_8x16_16_avx2\00"
@n186 = private unnamed_addr constant [13 x i8] c"ucmp_4x32_32\00"
@n187 = private unnamed_addr constant [18 x i8] c"ucmp_4x32_32_avx2\00"
@n188 = private unnamed_addr constant [13 x i8] c"ucmp_2x64_64\00"
@n189 = private unnamed_addr constant [18 x i8] c"ucmp_2x64_64_avx2\00"
@n190 = private unnamed_addr constant [12 x i8] c"ucmp_8x8_32\00"
@n191 = private unnamed_addr constant [17 x i8] c"ucmp_8x8_32_avx2\00"
@n192 = private unnamed_addr constant [12 x i8] c"ucmp_4x64_8\00"
@n193 = private unnamed_addr constant [17 x i8] c"ucmp_4x64_8_avx2\00"
@n194 = private unnamed_addr constant [13 x i8] c"ucmp_8x32_16\00"
@n195 = private unnamed_addr constant [18 x i8] c"ucmp_8x32_16_avx2\00"
@n196 = private unnamed_addr constant [12 x i8] c"ucmp_32x8_8\00"
@n197 = private unnamed_addr constant [17 x i8] c"ucmp_32x8_8_avx2\00"
@n198 = private unnamed_addr constant [13 x i8] c"ucmp_16x32_8\00"
@n199 = private unnamed_addr constant [18 x i8] c"ucmp_16x32_8_avx2\00"
@n200 = private unnamed_addr constant [13 x i8] c"ucmp_8x64_64\00"
@n201 = private unnamed_addr constant [18 x i8] c"ucmp_8x64_64_avx2\00"
@n202 = private unnamed_addr constant [12 x i8] c"ucmp_4x32_2\00"
@n203 = private unnamed_addr constant [17 x i8] c"ucmp_4x32_2_avx2\00"
@t_table = private constant [204 x ptr] [ptr @t_pmov_qb_128, ptr @t_pmov_qb_256, ptr @t_pmov_qb_512, ptr @t_pmov_qw_128, ptr @t_pmov_qw_256, ptr @t_pmov_qw_512, ptr @t_pmov_qd_128, ptr @t_pmov_qd_256, ptr @t_pmov_qd_512, ptr @t_pmov_db_128, ptr @t_pmov_db_256, ptr @t_pmov_db_512, ptr @t_pmov_dw_128, ptr @t_pmov_dw_256, ptr @t_pmov_dw_512, ptr @t_pmov_wb_128, ptr @t_pmov_wb_256, ptr @t_pmov_wb_512, ptr @t_pmovs_qb_128, ptr @t_pmovs_qb_256, ptr @t_pmovs_qb_512, ptr @t_pmovs_qw_128, ptr @t_pmovs_qw_256, ptr @t_pmovs_qw_512, ptr @t_pmovs_qd_128, ptr @t_pmovs_qd_256, ptr @t_pmovs_qd_512, ptr @t_pmovs_db_128, ptr @t_pmovs_db_256, ptr @t_pmovs_db_512, ptr @t_pmovs_dw_128, ptr @t_pmovs_dw_256, ptr @t_pmovs_dw_512, ptr @t_pmovs_wb_128, ptr @t_pmovs_wb_256, ptr @t_pmovs_wb_512, ptr @t_pmovus_qb_128, ptr @t_pmovus_qb_256, ptr @t_pmovus_qb_512, ptr @t_pmovus_qw_128, ptr @t_pmovus_qw_256, ptr @t_pmovus_qw_512, ptr @t_pmovus_qd_128, ptr @t_pmovus_qd_256, ptr @t_pmovus_qd_512, ptr @t_pmovus_db_128, ptr @t_pmovus_db_256, ptr @t_pmovus_db_512, ptr @t_pmovus_dw_128, ptr @t_pmovus_dw_256, ptr @t_pmovus_dw_512, ptr @t_pmovus_wb_128, ptr @t_pmovus_wb_256, ptr @t_pmovus_wb_512, ptr @t_scatter_dps, ptr @t_scatter_dpi, ptr @t_scatter_dpd, ptr @t_scatter_dpq, ptr @t_scatter_qps, ptr @t_scatter_qpi, ptr @t_scatter_qpd, ptr @t_scatter_qpq, ptr @t_scattersiv4_sf, ptr @t_gather3siv4_sf, ptr @t_scattersiv8_sf, ptr @t_gather3siv8_sf, ptr @t_scattersiv4_si, ptr @t_gather3siv4_si, ptr @t_scattersiv8_si, ptr @t_gather3siv8_si, ptr @t_scattersiv2_df, ptr @t_gather3siv2_df, ptr @t_scattersiv4_df, ptr @t_gather3siv4_df, ptr @t_scattersiv2_di, ptr @t_gather3siv2_di, ptr @t_scattersiv4_di, ptr @t_gather3siv4_di, ptr @t_scatterdiv4_sf, ptr @t_gather3div4_sf, ptr @t_scatterdiv8_sf, ptr @t_gather3div8_sf, ptr @t_scatterdiv4_si, ptr @t_gather3div4_si, ptr @t_scatterdiv8_si, ptr @t_gather3div8_si, ptr @t_scatterdiv2_df, ptr @t_gather3div2_df, ptr @t_scatterdiv4_df, ptr @t_gather3div4_df, ptr @t_scatterdiv2_di, ptr @t_gather3div2_di, ptr @t_scatterdiv4_di, ptr @t_gather3div4_di, ptr @t_gf2p8mulb_128, ptr @t_gf2p8affineqb_128, ptr @t_gf2p8affineinvqb_128, ptr @t_gf2p8mulb_256, ptr @t_gf2p8affineqb_256, ptr @t_gf2p8affineinvqb_256, ptr @t_gf2p8mulb_512, ptr @t_gf2p8affineqb_512, ptr @t_gf2p8affineinvqb_512, ptr @t_avx_cmp_ps_256_0, ptr @t_avx_cmp_ps_256_1, ptr @t_avx_cmp_ps_256_2, ptr @t_avx_cmp_ps_256_3, ptr @t_avx_cmp_ps_256_4, ptr @t_avx_cmp_ps_256_5, ptr @t_avx_cmp_ps_256_6, ptr @t_avx_cmp_ps_256_7, ptr @t_avx_cmp_ps_256_8, ptr @t_avx_cmp_ps_256_9, ptr @t_avx_cmp_ps_256_10, ptr @t_avx_cmp_ps_256_11, ptr @t_avx_cmp_ps_256_12, ptr @t_avx_cmp_ps_256_13, ptr @t_avx_cmp_ps_256_14, ptr @t_avx_cmp_ps_256_15, ptr @t_avx_cmp_ps_256_16, ptr @t_avx_cmp_ps_256_17, ptr @t_avx_cmp_ps_256_18, ptr @t_avx_cmp_ps_256_19, ptr @t_avx_cmp_ps_256_20, ptr @t_avx_cmp_ps_256_21, ptr @t_avx_cmp_ps_256_22, ptr @t_avx_cmp_ps_256_23, ptr @t_avx_cmp_ps_256_24, ptr @t_avx_cmp_ps_256_25, ptr @t_avx_cmp_ps_256_26, ptr @t_avx_cmp_ps_256_27, ptr @t_avx_cmp_ps_256_28, ptr @t_avx_cmp_ps_256_29, ptr @t_avx_cmp_ps_256_30, ptr @t_avx_cmp_ps_256_31, ptr @t_avx_cmp_pd_256_0, ptr @t_avx_cmp_pd_256_5, ptr @t_avx_cmp_pd_256_9, ptr @t_avx_cmp_pd_256_11, ptr @t_avx_cmp_pd_256_14, ptr @t_avx_cmp_pd_256_15, ptr @t_avx_cmp_pd_256_20, ptr @t_avx_cmp_pd_256_27, ptr @t_avx_cmp_pd_256_31, ptr @t_sse_cmp_ps_0, ptr @t_sse_cmp_ps_1, ptr @t_sse_cmp_ps_2, ptr @t_sse_cmp_ps_3, ptr @t_sse_cmp_ps_4, ptr @t_sse_cmp_ps_5, ptr @t_sse_cmp_ps_6, ptr @t_sse_cmp_ps_7, ptr @t_sse2_cmp_pd_0, ptr @t_sse2_cmp_pd_1, ptr @t_sse2_cmp_pd_2, ptr @t_sse2_cmp_pd_3, ptr @t_sse2_cmp_pd_4, ptr @t_sse2_cmp_pd_5, ptr @t_sse2_cmp_pd_6, ptr @t_sse2_cmp_pd_7, ptr @t_scmp_16x8_8, ptr @t_scmp_16x8_8_avx2, ptr @t_scmp_8x16_16, ptr @t_scmp_8x16_16_avx2, ptr @t_scmp_4x32_32, ptr @t_scmp_4x32_32_avx2, ptr @t_scmp_2x64_64, ptr @t_scmp_2x64_64_avx2, ptr @t_scmp_8x8_32, ptr @t_scmp_8x8_32_avx2, ptr @t_scmp_4x64_8, ptr @t_scmp_4x64_8_avx2, ptr @t_scmp_8x32_16, ptr @t_scmp_8x32_16_avx2, ptr @t_scmp_32x8_8, ptr @t_scmp_32x8_8_avx2, ptr @t_scmp_16x32_8, ptr @t_scmp_16x32_8_avx2, ptr @t_scmp_8x64_64, ptr @t_scmp_8x64_64_avx2, ptr @t_scmp_4x32_2, ptr @t_scmp_4x32_2_avx2, ptr @t_ucmp_16x8_8, ptr @t_ucmp_16x8_8_avx2, ptr @t_ucmp_8x16_16, ptr @t_ucmp_8x16_16_avx2, ptr @t_ucmp_4x32_32, ptr @t_ucmp_4x32_32_avx2, ptr @t_ucmp_2x64_64, ptr @t_ucmp_2x64_64_avx2, ptr @t_ucmp_8x8_32, ptr @t_ucmp_8x8_32_avx2, ptr @t_ucmp_4x64_8, ptr @t_ucmp_4x64_8_avx2, ptr @t_ucmp_8x32_16, ptr @t_ucmp_8x32_16_avx2, ptr @t_ucmp_32x8_8, ptr @t_ucmp_32x8_8_avx2, ptr @t_ucmp_16x32_8, ptr @t_ucmp_16x32_8_avx2, ptr @t_ucmp_8x64_64, ptr @t_ucmp_8x64_64_avx2, ptr @t_ucmp_4x32_2, ptr @t_ucmp_4x32_2_avx2]
@o_table = private constant [204 x ptr] [ptr @o_pmov_qb_128, ptr @o_pmov_qb_256, ptr @o_pmov_qb_512, ptr @o_pmov_qw_128, ptr @o_pmov_qw_256, ptr @o_pmov_qw_512, ptr @o_pmov_qd_128, ptr @o_pmov_qd_256, ptr @o_pmov_qd_512, ptr @o_pmov_db_128, ptr @o_pmov_db_256, ptr @o_pmov_db_512, ptr @o_pmov_dw_128, ptr @o_pmov_dw_256, ptr @o_pmov_dw_512, ptr @o_pmov_wb_128, ptr @o_pmov_wb_256, ptr @o_pmov_wb_512, ptr @o_pmovs_qb_128, ptr @o_pmovs_qb_256, ptr @o_pmovs_qb_512, ptr @o_pmovs_qw_128, ptr @o_pmovs_qw_256, ptr @o_pmovs_qw_512, ptr @o_pmovs_qd_128, ptr @o_pmovs_qd_256, ptr @o_pmovs_qd_512, ptr @o_pmovs_db_128, ptr @o_pmovs_db_256, ptr @o_pmovs_db_512, ptr @o_pmovs_dw_128, ptr @o_pmovs_dw_256, ptr @o_pmovs_dw_512, ptr @o_pmovs_wb_128, ptr @o_pmovs_wb_256, ptr @o_pmovs_wb_512, ptr @o_pmovus_qb_128, ptr @o_pmovus_qb_256, ptr @o_pmovus_qb_512, ptr @o_pmovus_qw_128, ptr @o_pmovus_qw_256, ptr @o_pmovus_qw_512, ptr @o_pmovus_qd_128, ptr @o_pmovus_qd_256, ptr @o_pmovus_qd_512, ptr @o_pmovus_db_128, ptr @o_pmovus_db_256, ptr @o_pmovus_db_512, ptr @o_pmovus_dw_128, ptr @o_pmovus_dw_256, ptr @o_pmovus_dw_512, ptr @o_pmovus_wb_128, ptr @o_pmovus_wb_256, ptr @o_pmovus_wb_512, ptr @o_scatter_dps, ptr @o_scatter_dpi, ptr @o_scatter_dpd, ptr @o_scatter_dpq, ptr @o_scatter_qps, ptr @o_scatter_qpi, ptr @o_scatter_qpd, ptr @o_scatter_qpq, ptr @o_scattersiv4_sf, ptr @o_gather3siv4_sf, ptr @o_scattersiv8_sf, ptr @o_gather3siv8_sf, ptr @o_scattersiv4_si, ptr @o_gather3siv4_si, ptr @o_scattersiv8_si, ptr @o_gather3siv8_si, ptr @o_scattersiv2_df, ptr @o_gather3siv2_df, ptr @o_scattersiv4_df, ptr @o_gather3siv4_df, ptr @o_scattersiv2_di, ptr @o_gather3siv2_di, ptr @o_scattersiv4_di, ptr @o_gather3siv4_di, ptr @o_scatterdiv4_sf, ptr @o_gather3div4_sf, ptr @o_scatterdiv8_sf, ptr @o_gather3div8_sf, ptr @o_scatterdiv4_si, ptr @o_gather3div4_si, ptr @o_scatterdiv8_si, ptr @o_gather3div8_si, ptr @o_scatterdiv2_df, ptr @o_gather3div2_df, ptr @o_scatterdiv4_df, ptr @o_gather3div4_df, ptr @o_scatterdiv2_di, ptr @o_gather3div2_di, ptr @o_scatterdiv4_di, ptr @o_gather3div4_di, ptr @o_gf2p8mulb_128, ptr @o_gf2p8affineqb_128, ptr @o_gf2p8affineinvqb_128, ptr @o_gf2p8mulb_256, ptr @o_gf2p8affineqb_256, ptr @o_gf2p8affineinvqb_256, ptr @o_gf2p8mulb_512, ptr @o_gf2p8affineqb_512, ptr @o_gf2p8affineinvqb_512, ptr @o_avx_cmp_ps_256_0, ptr @o_avx_cmp_ps_256_1, ptr @o_avx_cmp_ps_256_2, ptr @o_avx_cmp_ps_256_3, ptr @o_avx_cmp_ps_256_4, ptr @o_avx_cmp_ps_256_5, ptr @o_avx_cmp_ps_256_6, ptr @o_avx_cmp_ps_256_7, ptr @o_avx_cmp_ps_256_8, ptr @o_avx_cmp_ps_256_9, ptr @o_avx_cmp_ps_256_10, ptr @o_avx_cmp_ps_256_11, ptr @o_avx_cmp_ps_256_12, ptr @o_avx_cmp_ps_256_13, ptr @o_avx_cmp_ps_256_14, ptr @o_avx_cmp_ps_256_15, ptr @o_avx_cmp_ps_256_16, ptr @o_avx_cmp_ps_256_17, ptr @o_avx_cmp_ps_256_18, ptr @o_avx_cmp_ps_256_19, ptr @o_avx_cmp_ps_256_20, ptr @o_avx_cmp_ps_256_21, ptr @o_avx_cmp_ps_256_22, ptr @o_avx_cmp_ps_256_23, ptr @o_avx_cmp_ps_256_24, ptr @o_avx_cmp_ps_256_25, ptr @o_avx_cmp_ps_256_26, ptr @o_avx_cmp_ps_256_27, ptr @o_avx_cmp_ps_256_28, ptr @o_avx_cmp_ps_256_29, ptr @o_avx_cmp_ps_256_30, ptr @o_avx_cmp_ps_256_31, ptr @o_avx_cmp_pd_256_0, ptr @o_avx_cmp_pd_256_5, ptr @o_avx_cmp_pd_256_9, ptr @o_avx_cmp_pd_256_11, ptr @o_avx_cmp_pd_256_14, ptr @o_avx_cmp_pd_256_15, ptr @o_avx_cmp_pd_256_20, ptr @o_avx_cmp_pd_256_27, ptr @o_avx_cmp_pd_256_31, ptr @o_sse_cmp_ps_0, ptr @o_sse_cmp_ps_1, ptr @o_sse_cmp_ps_2, ptr @o_sse_cmp_ps_3, ptr @o_sse_cmp_ps_4, ptr @o_sse_cmp_ps_5, ptr @o_sse_cmp_ps_6, ptr @o_sse_cmp_ps_7, ptr @o_sse2_cmp_pd_0, ptr @o_sse2_cmp_pd_1, ptr @o_sse2_cmp_pd_2, ptr @o_sse2_cmp_pd_3, ptr @o_sse2_cmp_pd_4, ptr @o_sse2_cmp_pd_5, ptr @o_sse2_cmp_pd_6, ptr @o_sse2_cmp_pd_7, ptr @o_scmp_16x8_8, ptr @o_scmp_16x8_8_avx2, ptr @o_scmp_8x16_16, ptr @o_scmp_8x16_16_avx2, ptr @o_scmp_4x32_32, ptr @o_scmp_4x32_32_avx2, ptr @o_scmp_2x64_64, ptr @o_scmp_2x64_64_avx2, ptr @o_scmp_8x8_32, ptr @o_scmp_8x8_32_avx2, ptr @o_scmp_4x64_8, ptr @o_scmp_4x64_8_avx2, ptr @o_scmp_8x32_16, ptr @o_scmp_8x32_16_avx2, ptr @o_scmp_32x8_8, ptr @o_scmp_32x8_8_avx2, ptr @o_scmp_16x32_8, ptr @o_scmp_16x32_8_avx2, ptr @o_scmp_8x64_64, ptr @o_scmp_8x64_64_avx2, ptr @o_scmp_4x32_2, ptr @o_scmp_4x32_2_avx2, ptr @o_ucmp_16x8_8, ptr @o_ucmp_16x8_8_avx2, ptr @o_ucmp_8x16_16, ptr @o_ucmp_8x16_16_avx2, ptr @o_ucmp_4x32_32, ptr @o_ucmp_4x32_32_avx2, ptr @o_ucmp_2x64_64, ptr @o_ucmp_2x64_64_avx2, ptr @o_ucmp_8x8_32, ptr @o_ucmp_8x8_32_avx2, ptr @o_ucmp_4x64_8, ptr @o_ucmp_4x64_8_avx2, ptr @o_ucmp_8x32_16, ptr @o_ucmp_8x32_16_avx2, ptr @o_ucmp_32x8_8, ptr @o_ucmp_32x8_8_avx2, ptr @o_ucmp_16x32_8, ptr @o_ucmp_16x32_8_avx2, ptr @o_ucmp_8x64_64, ptr @o_ucmp_8x64_64_avx2, ptr @o_ucmp_4x32_2, ptr @o_ucmp_4x32_2_avx2]
@names = private constant [204 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31, ptr @n32, ptr @n33, ptr @n34, ptr @n35, ptr @n36, ptr @n37, ptr @n38, ptr @n39, ptr @n40, ptr @n41, ptr @n42, ptr @n43, ptr @n44, ptr @n45, ptr @n46, ptr @n47, ptr @n48, ptr @n49, ptr @n50, ptr @n51, ptr @n52, ptr @n53, ptr @n54, ptr @n55, ptr @n56, ptr @n57, ptr @n58, ptr @n59, ptr @n60, ptr @n61, ptr @n62, ptr @n63, ptr @n64, ptr @n65, ptr @n66, ptr @n67, ptr @n68, ptr @n69, ptr @n70, ptr @n71, ptr @n72, ptr @n73, ptr @n74, ptr @n75, ptr @n76, ptr @n77, ptr @n78, ptr @n79, ptr @n80, ptr @n81, ptr @n82, ptr @n83, ptr @n84, ptr @n85, ptr @n86, ptr @n87, ptr @n88, ptr @n89, ptr @n90, ptr @n91, ptr @n92, ptr @n93, ptr @n94, ptr @n95, ptr @n96, ptr @n97, ptr @n98, ptr @n99, ptr @n100, ptr @n101, ptr @n102, ptr @n103, ptr @n104, ptr @n105, ptr @n106, ptr @n107, ptr @n108, ptr @n109, ptr @n110, ptr @n111, ptr @n112, ptr @n113, ptr @n114, ptr @n115, ptr @n116, ptr @n117, ptr @n118, ptr @n119, ptr @n120, ptr @n121, ptr @n122, ptr @n123, ptr @n124, ptr @n125, ptr @n126, ptr @n127, ptr @n128, ptr @n129, ptr @n130, ptr @n131, ptr @n132, ptr @n133, ptr @n134, ptr @n135, ptr @n136, ptr @n137, ptr @n138, ptr @n139, ptr @n140, ptr @n141, ptr @n142, ptr @n143, ptr @n144, ptr @n145, ptr @n146, ptr @n147, ptr @n148, ptr @n149, ptr @n150, ptr @n151, ptr @n152, ptr @n153, ptr @n154, ptr @n155, ptr @n156, ptr @n157, ptr @n158, ptr @n159, ptr @n160, ptr @n161, ptr @n162, ptr @n163, ptr @n164, ptr @n165, ptr @n166, ptr @n167, ptr @n168, ptr @n169, ptr @n170, ptr @n171, ptr @n172, ptr @n173, ptr @n174, ptr @n175, ptr @n176, ptr @n177, ptr @n178, ptr @n179, ptr @n180, ptr @n181, ptr @n182, ptr @n183, ptr @n184, ptr @n185, ptr @n186, ptr @n187, ptr @n188, ptr @n189, ptr @n190, ptr @n191, ptr @n192, ptr @n193, ptr @n194, ptr @n195, ptr @n196, ptr @n197, ptr @n198, ptr @n199, ptr @n200, ptr @n201, ptr @n202, ptr @n203]
@in = internal global [2048 x i8] zeroinitializer, align 64
@ours = internal global [2048 x i8] zeroinitializer, align 64
@oracle = internal global [2048 x i8] zeroinitializer, align 64
@floats = private constant [8 x float] [float 0.0, float -0.0, float 1.0, float -1.0, float 0x7FF0000000000000, float 0xFFF0000000000000, float 0x7FF8000000000000, float 2.0]
@doubles = private constant [8 x double] [double 0.0, double -0.0, double 1.0, double -1.0, double 0x7FF0000000000000, double 0xFFF0000000000000, double 0x7FF8000000000000, double 2.0]

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

declare void @t_pmov_qb_128(ptr, ptr)
declare void @t_pmov_qb_256(ptr, ptr)
declare void @t_pmov_qb_512(ptr, ptr)
declare void @t_pmov_qw_128(ptr, ptr)
declare void @t_pmov_qw_256(ptr, ptr)
declare void @t_pmov_qw_512(ptr, ptr)
declare void @t_pmov_qd_128(ptr, ptr)
declare void @t_pmov_qd_256(ptr, ptr)
declare void @t_pmov_qd_512(ptr, ptr)
declare void @t_pmov_db_128(ptr, ptr)
declare void @t_pmov_db_256(ptr, ptr)
declare void @t_pmov_db_512(ptr, ptr)
declare void @t_pmov_dw_128(ptr, ptr)
declare void @t_pmov_dw_256(ptr, ptr)
declare void @t_pmov_dw_512(ptr, ptr)
declare void @t_pmov_wb_128(ptr, ptr)
declare void @t_pmov_wb_256(ptr, ptr)
declare void @t_pmov_wb_512(ptr, ptr)
declare void @t_pmovs_qb_128(ptr, ptr)
declare void @t_pmovs_qb_256(ptr, ptr)
declare void @t_pmovs_qb_512(ptr, ptr)
declare void @t_pmovs_qw_128(ptr, ptr)
declare void @t_pmovs_qw_256(ptr, ptr)
declare void @t_pmovs_qw_512(ptr, ptr)
declare void @t_pmovs_qd_128(ptr, ptr)
declare void @t_pmovs_qd_256(ptr, ptr)
declare void @t_pmovs_qd_512(ptr, ptr)
declare void @t_pmovs_db_128(ptr, ptr)
declare void @t_pmovs_db_256(ptr, ptr)
declare void @t_pmovs_db_512(ptr, ptr)
declare void @t_pmovs_dw_128(ptr, ptr)
declare void @t_pmovs_dw_256(ptr, ptr)
declare void @t_pmovs_dw_512(ptr, ptr)
declare void @t_pmovs_wb_128(ptr, ptr)
declare void @t_pmovs_wb_256(ptr, ptr)
declare void @t_pmovs_wb_512(ptr, ptr)
declare void @t_pmovus_qb_128(ptr, ptr)
declare void @t_pmovus_qb_256(ptr, ptr)
declare void @t_pmovus_qb_512(ptr, ptr)
declare void @t_pmovus_qw_128(ptr, ptr)
declare void @t_pmovus_qw_256(ptr, ptr)
declare void @t_pmovus_qw_512(ptr, ptr)
declare void @t_pmovus_qd_128(ptr, ptr)
declare void @t_pmovus_qd_256(ptr, ptr)
declare void @t_pmovus_qd_512(ptr, ptr)
declare void @t_pmovus_db_128(ptr, ptr)
declare void @t_pmovus_db_256(ptr, ptr)
declare void @t_pmovus_db_512(ptr, ptr)
declare void @t_pmovus_dw_128(ptr, ptr)
declare void @t_pmovus_dw_256(ptr, ptr)
declare void @t_pmovus_dw_512(ptr, ptr)
declare void @t_pmovus_wb_128(ptr, ptr)
declare void @t_pmovus_wb_256(ptr, ptr)
declare void @t_pmovus_wb_512(ptr, ptr)
declare void @t_scatter_dps(ptr, ptr)
declare void @t_scatter_dpi(ptr, ptr)
declare void @t_scatter_dpd(ptr, ptr)
declare void @t_scatter_dpq(ptr, ptr)
declare void @t_scatter_qps(ptr, ptr)
declare void @t_scatter_qpi(ptr, ptr)
declare void @t_scatter_qpd(ptr, ptr)
declare void @t_scatter_qpq(ptr, ptr)
declare void @t_scattersiv4_sf(ptr, ptr)
declare void @t_gather3siv4_sf(ptr, ptr)
declare void @t_scattersiv8_sf(ptr, ptr)
declare void @t_gather3siv8_sf(ptr, ptr)
declare void @t_scattersiv4_si(ptr, ptr)
declare void @t_gather3siv4_si(ptr, ptr)
declare void @t_scattersiv8_si(ptr, ptr)
declare void @t_gather3siv8_si(ptr, ptr)
declare void @t_scattersiv2_df(ptr, ptr)
declare void @t_gather3siv2_df(ptr, ptr)
declare void @t_scattersiv4_df(ptr, ptr)
declare void @t_gather3siv4_df(ptr, ptr)
declare void @t_scattersiv2_di(ptr, ptr)
declare void @t_gather3siv2_di(ptr, ptr)
declare void @t_scattersiv4_di(ptr, ptr)
declare void @t_gather3siv4_di(ptr, ptr)
declare void @t_scatterdiv4_sf(ptr, ptr)
declare void @t_gather3div4_sf(ptr, ptr)
declare void @t_scatterdiv8_sf(ptr, ptr)
declare void @t_gather3div8_sf(ptr, ptr)
declare void @t_scatterdiv4_si(ptr, ptr)
declare void @t_gather3div4_si(ptr, ptr)
declare void @t_scatterdiv8_si(ptr, ptr)
declare void @t_gather3div8_si(ptr, ptr)
declare void @t_scatterdiv2_df(ptr, ptr)
declare void @t_gather3div2_df(ptr, ptr)
declare void @t_scatterdiv4_df(ptr, ptr)
declare void @t_gather3div4_df(ptr, ptr)
declare void @t_scatterdiv2_di(ptr, ptr)
declare void @t_gather3div2_di(ptr, ptr)
declare void @t_scatterdiv4_di(ptr, ptr)
declare void @t_gather3div4_di(ptr, ptr)
declare void @t_gf2p8mulb_128(ptr, ptr)
declare void @t_gf2p8affineqb_128(ptr, ptr)
declare void @t_gf2p8affineinvqb_128(ptr, ptr)
declare void @t_gf2p8mulb_256(ptr, ptr)
declare void @t_gf2p8affineqb_256(ptr, ptr)
declare void @t_gf2p8affineinvqb_256(ptr, ptr)
declare void @t_gf2p8mulb_512(ptr, ptr)
declare void @t_gf2p8affineqb_512(ptr, ptr)
declare void @t_gf2p8affineinvqb_512(ptr, ptr)
declare void @t_avx_cmp_ps_256_0(ptr, ptr)
declare void @t_avx_cmp_ps_256_1(ptr, ptr)
declare void @t_avx_cmp_ps_256_2(ptr, ptr)
declare void @t_avx_cmp_ps_256_3(ptr, ptr)
declare void @t_avx_cmp_ps_256_4(ptr, ptr)
declare void @t_avx_cmp_ps_256_5(ptr, ptr)
declare void @t_avx_cmp_ps_256_6(ptr, ptr)
declare void @t_avx_cmp_ps_256_7(ptr, ptr)
declare void @t_avx_cmp_ps_256_8(ptr, ptr)
declare void @t_avx_cmp_ps_256_9(ptr, ptr)
declare void @t_avx_cmp_ps_256_10(ptr, ptr)
declare void @t_avx_cmp_ps_256_11(ptr, ptr)
declare void @t_avx_cmp_ps_256_12(ptr, ptr)
declare void @t_avx_cmp_ps_256_13(ptr, ptr)
declare void @t_avx_cmp_ps_256_14(ptr, ptr)
declare void @t_avx_cmp_ps_256_15(ptr, ptr)
declare void @t_avx_cmp_ps_256_16(ptr, ptr)
declare void @t_avx_cmp_ps_256_17(ptr, ptr)
declare void @t_avx_cmp_ps_256_18(ptr, ptr)
declare void @t_avx_cmp_ps_256_19(ptr, ptr)
declare void @t_avx_cmp_ps_256_20(ptr, ptr)
declare void @t_avx_cmp_ps_256_21(ptr, ptr)
declare void @t_avx_cmp_ps_256_22(ptr, ptr)
declare void @t_avx_cmp_ps_256_23(ptr, ptr)
declare void @t_avx_cmp_ps_256_24(ptr, ptr)
declare void @t_avx_cmp_ps_256_25(ptr, ptr)
declare void @t_avx_cmp_ps_256_26(ptr, ptr)
declare void @t_avx_cmp_ps_256_27(ptr, ptr)
declare void @t_avx_cmp_ps_256_28(ptr, ptr)
declare void @t_avx_cmp_ps_256_29(ptr, ptr)
declare void @t_avx_cmp_ps_256_30(ptr, ptr)
declare void @t_avx_cmp_ps_256_31(ptr, ptr)
declare void @t_avx_cmp_pd_256_0(ptr, ptr)
declare void @t_avx_cmp_pd_256_5(ptr, ptr)
declare void @t_avx_cmp_pd_256_9(ptr, ptr)
declare void @t_avx_cmp_pd_256_11(ptr, ptr)
declare void @t_avx_cmp_pd_256_14(ptr, ptr)
declare void @t_avx_cmp_pd_256_15(ptr, ptr)
declare void @t_avx_cmp_pd_256_20(ptr, ptr)
declare void @t_avx_cmp_pd_256_27(ptr, ptr)
declare void @t_avx_cmp_pd_256_31(ptr, ptr)
declare void @t_sse_cmp_ps_0(ptr, ptr)
declare void @t_sse_cmp_ps_1(ptr, ptr)
declare void @t_sse_cmp_ps_2(ptr, ptr)
declare void @t_sse_cmp_ps_3(ptr, ptr)
declare void @t_sse_cmp_ps_4(ptr, ptr)
declare void @t_sse_cmp_ps_5(ptr, ptr)
declare void @t_sse_cmp_ps_6(ptr, ptr)
declare void @t_sse_cmp_ps_7(ptr, ptr)
declare void @t_sse2_cmp_pd_0(ptr, ptr)
declare void @t_sse2_cmp_pd_1(ptr, ptr)
declare void @t_sse2_cmp_pd_2(ptr, ptr)
declare void @t_sse2_cmp_pd_3(ptr, ptr)
declare void @t_sse2_cmp_pd_4(ptr, ptr)
declare void @t_sse2_cmp_pd_5(ptr, ptr)
declare void @t_sse2_cmp_pd_6(ptr, ptr)
declare void @t_sse2_cmp_pd_7(ptr, ptr)
declare void @t_scmp_16x8_8(ptr, ptr)
declare void @t_scmp_16x8_8_avx2(ptr, ptr)
declare void @t_scmp_8x16_16(ptr, ptr)
declare void @t_scmp_8x16_16_avx2(ptr, ptr)
declare void @t_scmp_4x32_32(ptr, ptr)
declare void @t_scmp_4x32_32_avx2(ptr, ptr)
declare void @t_scmp_2x64_64(ptr, ptr)
declare void @t_scmp_2x64_64_avx2(ptr, ptr)
declare void @t_scmp_8x8_32(ptr, ptr)
declare void @t_scmp_8x8_32_avx2(ptr, ptr)
declare void @t_scmp_4x64_8(ptr, ptr)
declare void @t_scmp_4x64_8_avx2(ptr, ptr)
declare void @t_scmp_8x32_16(ptr, ptr)
declare void @t_scmp_8x32_16_avx2(ptr, ptr)
declare void @t_scmp_32x8_8(ptr, ptr)
declare void @t_scmp_32x8_8_avx2(ptr, ptr)
declare void @t_scmp_16x32_8(ptr, ptr)
declare void @t_scmp_16x32_8_avx2(ptr, ptr)
declare void @t_scmp_8x64_64(ptr, ptr)
declare void @t_scmp_8x64_64_avx2(ptr, ptr)
declare void @t_scmp_4x32_2(ptr, ptr)
declare void @t_scmp_4x32_2_avx2(ptr, ptr)
declare void @t_ucmp_16x8_8(ptr, ptr)
declare void @t_ucmp_16x8_8_avx2(ptr, ptr)
declare void @t_ucmp_8x16_16(ptr, ptr)
declare void @t_ucmp_8x16_16_avx2(ptr, ptr)
declare void @t_ucmp_4x32_32(ptr, ptr)
declare void @t_ucmp_4x32_32_avx2(ptr, ptr)
declare void @t_ucmp_2x64_64(ptr, ptr)
declare void @t_ucmp_2x64_64_avx2(ptr, ptr)
declare void @t_ucmp_8x8_32(ptr, ptr)
declare void @t_ucmp_8x8_32_avx2(ptr, ptr)
declare void @t_ucmp_4x64_8(ptr, ptr)
declare void @t_ucmp_4x64_8_avx2(ptr, ptr)
declare void @t_ucmp_8x32_16(ptr, ptr)
declare void @t_ucmp_8x32_16_avx2(ptr, ptr)
declare void @t_ucmp_32x8_8(ptr, ptr)
declare void @t_ucmp_32x8_8_avx2(ptr, ptr)
declare void @t_ucmp_16x32_8(ptr, ptr)
declare void @t_ucmp_16x32_8_avx2(ptr, ptr)
declare void @t_ucmp_8x64_64(ptr, ptr)
declare void @t_ucmp_8x64_64_avx2(ptr, ptr)
declare void @t_ucmp_4x32_2(ptr, ptr)
declare void @t_ucmp_4x32_2_avx2(ptr, ptr)
declare void @o_pmov_qb_128(ptr, ptr)
declare void @o_pmov_qb_256(ptr, ptr)
declare void @o_pmov_qb_512(ptr, ptr)
declare void @o_pmov_qw_128(ptr, ptr)
declare void @o_pmov_qw_256(ptr, ptr)
declare void @o_pmov_qw_512(ptr, ptr)
declare void @o_pmov_qd_128(ptr, ptr)
declare void @o_pmov_qd_256(ptr, ptr)
declare void @o_pmov_qd_512(ptr, ptr)
declare void @o_pmov_db_128(ptr, ptr)
declare void @o_pmov_db_256(ptr, ptr)
declare void @o_pmov_db_512(ptr, ptr)
declare void @o_pmov_dw_128(ptr, ptr)
declare void @o_pmov_dw_256(ptr, ptr)
declare void @o_pmov_dw_512(ptr, ptr)
declare void @o_pmov_wb_128(ptr, ptr)
declare void @o_pmov_wb_256(ptr, ptr)
declare void @o_pmov_wb_512(ptr, ptr)
declare void @o_pmovs_qb_128(ptr, ptr)
declare void @o_pmovs_qb_256(ptr, ptr)
declare void @o_pmovs_qb_512(ptr, ptr)
declare void @o_pmovs_qw_128(ptr, ptr)
declare void @o_pmovs_qw_256(ptr, ptr)
declare void @o_pmovs_qw_512(ptr, ptr)
declare void @o_pmovs_qd_128(ptr, ptr)
declare void @o_pmovs_qd_256(ptr, ptr)
declare void @o_pmovs_qd_512(ptr, ptr)
declare void @o_pmovs_db_128(ptr, ptr)
declare void @o_pmovs_db_256(ptr, ptr)
declare void @o_pmovs_db_512(ptr, ptr)
declare void @o_pmovs_dw_128(ptr, ptr)
declare void @o_pmovs_dw_256(ptr, ptr)
declare void @o_pmovs_dw_512(ptr, ptr)
declare void @o_pmovs_wb_128(ptr, ptr)
declare void @o_pmovs_wb_256(ptr, ptr)
declare void @o_pmovs_wb_512(ptr, ptr)
declare void @o_pmovus_qb_128(ptr, ptr)
declare void @o_pmovus_qb_256(ptr, ptr)
declare void @o_pmovus_qb_512(ptr, ptr)
declare void @o_pmovus_qw_128(ptr, ptr)
declare void @o_pmovus_qw_256(ptr, ptr)
declare void @o_pmovus_qw_512(ptr, ptr)
declare void @o_pmovus_qd_128(ptr, ptr)
declare void @o_pmovus_qd_256(ptr, ptr)
declare void @o_pmovus_qd_512(ptr, ptr)
declare void @o_pmovus_db_128(ptr, ptr)
declare void @o_pmovus_db_256(ptr, ptr)
declare void @o_pmovus_db_512(ptr, ptr)
declare void @o_pmovus_dw_128(ptr, ptr)
declare void @o_pmovus_dw_256(ptr, ptr)
declare void @o_pmovus_dw_512(ptr, ptr)
declare void @o_pmovus_wb_128(ptr, ptr)
declare void @o_pmovus_wb_256(ptr, ptr)
declare void @o_pmovus_wb_512(ptr, ptr)
declare void @o_scatter_dps(ptr, ptr)
declare void @o_scatter_dpi(ptr, ptr)
declare void @o_scatter_dpd(ptr, ptr)
declare void @o_scatter_dpq(ptr, ptr)
declare void @o_scatter_qps(ptr, ptr)
declare void @o_scatter_qpi(ptr, ptr)
declare void @o_scatter_qpd(ptr, ptr)
declare void @o_scatter_qpq(ptr, ptr)
declare void @o_scattersiv4_sf(ptr, ptr)
declare void @o_gather3siv4_sf(ptr, ptr)
declare void @o_scattersiv8_sf(ptr, ptr)
declare void @o_gather3siv8_sf(ptr, ptr)
declare void @o_scattersiv4_si(ptr, ptr)
declare void @o_gather3siv4_si(ptr, ptr)
declare void @o_scattersiv8_si(ptr, ptr)
declare void @o_gather3siv8_si(ptr, ptr)
declare void @o_scattersiv2_df(ptr, ptr)
declare void @o_gather3siv2_df(ptr, ptr)
declare void @o_scattersiv4_df(ptr, ptr)
declare void @o_gather3siv4_df(ptr, ptr)
declare void @o_scattersiv2_di(ptr, ptr)
declare void @o_gather3siv2_di(ptr, ptr)
declare void @o_scattersiv4_di(ptr, ptr)
declare void @o_gather3siv4_di(ptr, ptr)
declare void @o_scatterdiv4_sf(ptr, ptr)
declare void @o_gather3div4_sf(ptr, ptr)
declare void @o_scatterdiv8_sf(ptr, ptr)
declare void @o_gather3div8_sf(ptr, ptr)
declare void @o_scatterdiv4_si(ptr, ptr)
declare void @o_gather3div4_si(ptr, ptr)
declare void @o_scatterdiv8_si(ptr, ptr)
declare void @o_gather3div8_si(ptr, ptr)
declare void @o_scatterdiv2_df(ptr, ptr)
declare void @o_gather3div2_df(ptr, ptr)
declare void @o_scatterdiv4_df(ptr, ptr)
declare void @o_gather3div4_df(ptr, ptr)
declare void @o_scatterdiv2_di(ptr, ptr)
declare void @o_gather3div2_di(ptr, ptr)
declare void @o_scatterdiv4_di(ptr, ptr)
declare void @o_gather3div4_di(ptr, ptr)
declare void @o_gf2p8mulb_128(ptr, ptr)
declare void @o_gf2p8affineqb_128(ptr, ptr)
declare void @o_gf2p8affineinvqb_128(ptr, ptr)
declare void @o_gf2p8mulb_256(ptr, ptr)
declare void @o_gf2p8affineqb_256(ptr, ptr)
declare void @o_gf2p8affineinvqb_256(ptr, ptr)
declare void @o_gf2p8mulb_512(ptr, ptr)
declare void @o_gf2p8affineqb_512(ptr, ptr)
declare void @o_gf2p8affineinvqb_512(ptr, ptr)
declare void @o_avx_cmp_ps_256_0(ptr, ptr)
declare void @o_avx_cmp_ps_256_1(ptr, ptr)
declare void @o_avx_cmp_ps_256_2(ptr, ptr)
declare void @o_avx_cmp_ps_256_3(ptr, ptr)
declare void @o_avx_cmp_ps_256_4(ptr, ptr)
declare void @o_avx_cmp_ps_256_5(ptr, ptr)
declare void @o_avx_cmp_ps_256_6(ptr, ptr)
declare void @o_avx_cmp_ps_256_7(ptr, ptr)
declare void @o_avx_cmp_ps_256_8(ptr, ptr)
declare void @o_avx_cmp_ps_256_9(ptr, ptr)
declare void @o_avx_cmp_ps_256_10(ptr, ptr)
declare void @o_avx_cmp_ps_256_11(ptr, ptr)
declare void @o_avx_cmp_ps_256_12(ptr, ptr)
declare void @o_avx_cmp_ps_256_13(ptr, ptr)
declare void @o_avx_cmp_ps_256_14(ptr, ptr)
declare void @o_avx_cmp_ps_256_15(ptr, ptr)
declare void @o_avx_cmp_ps_256_16(ptr, ptr)
declare void @o_avx_cmp_ps_256_17(ptr, ptr)
declare void @o_avx_cmp_ps_256_18(ptr, ptr)
declare void @o_avx_cmp_ps_256_19(ptr, ptr)
declare void @o_avx_cmp_ps_256_20(ptr, ptr)
declare void @o_avx_cmp_ps_256_21(ptr, ptr)
declare void @o_avx_cmp_ps_256_22(ptr, ptr)
declare void @o_avx_cmp_ps_256_23(ptr, ptr)
declare void @o_avx_cmp_ps_256_24(ptr, ptr)
declare void @o_avx_cmp_ps_256_25(ptr, ptr)
declare void @o_avx_cmp_ps_256_26(ptr, ptr)
declare void @o_avx_cmp_ps_256_27(ptr, ptr)
declare void @o_avx_cmp_ps_256_28(ptr, ptr)
declare void @o_avx_cmp_ps_256_29(ptr, ptr)
declare void @o_avx_cmp_ps_256_30(ptr, ptr)
declare void @o_avx_cmp_ps_256_31(ptr, ptr)
declare void @o_avx_cmp_pd_256_0(ptr, ptr)
declare void @o_avx_cmp_pd_256_5(ptr, ptr)
declare void @o_avx_cmp_pd_256_9(ptr, ptr)
declare void @o_avx_cmp_pd_256_11(ptr, ptr)
declare void @o_avx_cmp_pd_256_14(ptr, ptr)
declare void @o_avx_cmp_pd_256_15(ptr, ptr)
declare void @o_avx_cmp_pd_256_20(ptr, ptr)
declare void @o_avx_cmp_pd_256_27(ptr, ptr)
declare void @o_avx_cmp_pd_256_31(ptr, ptr)
declare void @o_sse_cmp_ps_0(ptr, ptr)
declare void @o_sse_cmp_ps_1(ptr, ptr)
declare void @o_sse_cmp_ps_2(ptr, ptr)
declare void @o_sse_cmp_ps_3(ptr, ptr)
declare void @o_sse_cmp_ps_4(ptr, ptr)
declare void @o_sse_cmp_ps_5(ptr, ptr)
declare void @o_sse_cmp_ps_6(ptr, ptr)
declare void @o_sse_cmp_ps_7(ptr, ptr)
declare void @o_sse2_cmp_pd_0(ptr, ptr)
declare void @o_sse2_cmp_pd_1(ptr, ptr)
declare void @o_sse2_cmp_pd_2(ptr, ptr)
declare void @o_sse2_cmp_pd_3(ptr, ptr)
declare void @o_sse2_cmp_pd_4(ptr, ptr)
declare void @o_sse2_cmp_pd_5(ptr, ptr)
declare void @o_sse2_cmp_pd_6(ptr, ptr)
declare void @o_sse2_cmp_pd_7(ptr, ptr)
declare void @o_scmp_16x8_8(ptr, ptr)
declare void @o_scmp_16x8_8_avx2(ptr, ptr)
declare void @o_scmp_8x16_16(ptr, ptr)
declare void @o_scmp_8x16_16_avx2(ptr, ptr)
declare void @o_scmp_4x32_32(ptr, ptr)
declare void @o_scmp_4x32_32_avx2(ptr, ptr)
declare void @o_scmp_2x64_64(ptr, ptr)
declare void @o_scmp_2x64_64_avx2(ptr, ptr)
declare void @o_scmp_8x8_32(ptr, ptr)
declare void @o_scmp_8x8_32_avx2(ptr, ptr)
declare void @o_scmp_4x64_8(ptr, ptr)
declare void @o_scmp_4x64_8_avx2(ptr, ptr)
declare void @o_scmp_8x32_16(ptr, ptr)
declare void @o_scmp_8x32_16_avx2(ptr, ptr)
declare void @o_scmp_32x8_8(ptr, ptr)
declare void @o_scmp_32x8_8_avx2(ptr, ptr)
declare void @o_scmp_16x32_8(ptr, ptr)
declare void @o_scmp_16x32_8_avx2(ptr, ptr)
declare void @o_scmp_8x64_64(ptr, ptr)
declare void @o_scmp_8x64_64_avx2(ptr, ptr)
declare void @o_scmp_4x32_2(ptr, ptr)
declare void @o_scmp_4x32_2_avx2(ptr, ptr)
declare void @o_ucmp_16x8_8(ptr, ptr)
declare void @o_ucmp_16x8_8_avx2(ptr, ptr)
declare void @o_ucmp_8x16_16(ptr, ptr)
declare void @o_ucmp_8x16_16_avx2(ptr, ptr)
declare void @o_ucmp_4x32_32(ptr, ptr)
declare void @o_ucmp_4x32_32_avx2(ptr, ptr)
declare void @o_ucmp_2x64_64(ptr, ptr)
declare void @o_ucmp_2x64_64_avx2(ptr, ptr)
declare void @o_ucmp_8x8_32(ptr, ptr)
declare void @o_ucmp_8x8_32_avx2(ptr, ptr)
declare void @o_ucmp_4x64_8(ptr, ptr)
declare void @o_ucmp_4x64_8_avx2(ptr, ptr)
declare void @o_ucmp_8x32_16(ptr, ptr)
declare void @o_ucmp_8x32_16_avx2(ptr, ptr)
declare void @o_ucmp_32x8_8(ptr, ptr)
declare void @o_ucmp_32x8_8_avx2(ptr, ptr)
declare void @o_ucmp_16x32_8(ptr, ptr)
declare void @o_ucmp_16x32_8_avx2(ptr, ptr)
declare void @o_ucmp_8x64_64(ptr, ptr)
declare void @o_ucmp_8x64_64_avx2(ptr, ptr)
declare void @o_ucmp_4x32_2(ptr, ptr)
declare void @o_ucmp_4x32_2_avx2(ptr, ptr)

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
  %last = icmp eq i64 %k.next, 204
  br i1 %last, label %done, label %function
done:
  ret i32 %failures.next
}
