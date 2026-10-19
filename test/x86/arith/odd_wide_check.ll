target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i65 @add65(i65, i65)
declare i65 @sub65(i65, i65)
declare i65 @mul65(i65, i65)
declare i65 @shl65(i65, i65)
declare i65 @lshr65(i65, i65)
declare i65 @ashr65(i65, i65)
declare i1 @slt65(i65, i65)
declare i1 @sle65(i65, i65)
declare i1 @sgt65(i65, i65)
declare i1 @sge65(i65, i65)
declare i1 @ult65(i65, i65)
declare i1 @ule65(i65, i65)
declare i1 @ugt65(i65, i65)
declare i1 @uge65(i65, i65)
declare i1 @eq65(i65, i65)
declare i1 @ne65(i65, i65)
declare i128 @zext65(i65)
declare i128 @sext65(i65)
declare i65 @trunc65(i128)
declare i65 @stack65(i64, i64, i64, i64, i64, i65, i64)
declare i65 @relay65(i65, i64)
declare i80 @add80(i80, i80)
declare i80 @sub80(i80, i80)
declare i80 @mul80(i80, i80)
declare i80 @shl80(i80, i80)
declare i80 @lshr80(i80, i80)
declare i80 @ashr80(i80, i80)
declare i1 @slt80(i80, i80)
declare i1 @sle80(i80, i80)
declare i1 @sgt80(i80, i80)
declare i1 @sge80(i80, i80)
declare i1 @ult80(i80, i80)
declare i1 @ule80(i80, i80)
declare i1 @ugt80(i80, i80)
declare i1 @uge80(i80, i80)
declare i1 @eq80(i80, i80)
declare i1 @ne80(i80, i80)
declare i128 @zext80(i80)
declare i128 @sext80(i80)
declare i80 @trunc80(i128)
declare i80 @stack80(i64, i64, i64, i64, i64, i80, i64)
declare i80 @relay80(i80, i64)
declare i96 @add96(i96, i96)
declare i96 @sub96(i96, i96)
declare i96 @mul96(i96, i96)
declare i96 @shl96(i96, i96)
declare i96 @lshr96(i96, i96)
declare i96 @ashr96(i96, i96)
declare i1 @slt96(i96, i96)
declare i1 @sle96(i96, i96)
declare i1 @sgt96(i96, i96)
declare i1 @sge96(i96, i96)
declare i1 @ult96(i96, i96)
declare i1 @ule96(i96, i96)
declare i1 @ugt96(i96, i96)
declare i1 @uge96(i96, i96)
declare i1 @eq96(i96, i96)
declare i1 @ne96(i96, i96)
declare i128 @zext96(i96)
declare i128 @sext96(i96)
declare i96 @trunc96(i128)
declare i96 @stack96(i64, i64, i64, i64, i64, i96, i64)
declare i96 @relay96(i96, i64)
declare i127 @add127(i127, i127)
declare i127 @sub127(i127, i127)
declare i127 @mul127(i127, i127)
declare i127 @shl127(i127, i127)
declare i127 @lshr127(i127, i127)
declare i127 @ashr127(i127, i127)
declare i1 @slt127(i127, i127)
declare i1 @sle127(i127, i127)
declare i1 @sgt127(i127, i127)
declare i1 @sge127(i127, i127)
declare i1 @ult127(i127, i127)
declare i1 @ule127(i127, i127)
declare i1 @ugt127(i127, i127)
declare i1 @uge127(i127, i127)
declare i1 @eq127(i127, i127)
declare i1 @ne127(i127, i127)
declare i128 @zext127(i127)
declare i128 @sext127(i127)
declare i127 @trunc127(i128)
declare i127 @stack127(i64, i64, i64, i64, i64, i127, i64)
declare i127 @relay127(i127, i64)
declare i32 @puts(ptr)
@failures = internal global i32 0

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}
@name0 = private constant [8 x i8] c"add65.0\00"
@name1 = private constant [8 x i8] c"add65.1\00"
@name2 = private constant [8 x i8] c"add65.2\00"
@name3 = private constant [8 x i8] c"add65.3\00"
@name4 = private constant [8 x i8] c"add65.4\00"
@name5 = private constant [8 x i8] c"add65.5\00"
@name6 = private constant [8 x i8] c"sub65.6\00"
@name7 = private constant [8 x i8] c"sub65.7\00"
@name8 = private constant [8 x i8] c"sub65.8\00"
@name9 = private constant [8 x i8] c"sub65.9\00"
@name10 = private constant [9 x i8] c"sub65.10\00"
@name11 = private constant [9 x i8] c"sub65.11\00"
@name12 = private constant [9 x i8] c"mul65.12\00"
@name13 = private constant [9 x i8] c"mul65.13\00"
@name14 = private constant [9 x i8] c"mul65.14\00"
@name15 = private constant [9 x i8] c"mul65.15\00"
@name16 = private constant [9 x i8] c"mul65.16\00"
@name17 = private constant [9 x i8] c"mul65.17\00"
@name18 = private constant [9 x i8] c"shl65.18\00"
@name19 = private constant [9 x i8] c"shl65.19\00"
@name20 = private constant [9 x i8] c"shl65.20\00"
@name21 = private constant [9 x i8] c"shl65.21\00"
@name22 = private constant [9 x i8] c"shl65.22\00"
@name23 = private constant [9 x i8] c"shl65.23\00"
@name24 = private constant [9 x i8] c"shl65.24\00"
@name25 = private constant [9 x i8] c"shl65.25\00"
@name26 = private constant [9 x i8] c"shl65.26\00"
@name27 = private constant [9 x i8] c"shl65.27\00"
@name28 = private constant [9 x i8] c"shl65.28\00"
@name29 = private constant [9 x i8] c"shl65.29\00"
@name30 = private constant [9 x i8] c"shl65.30\00"
@name31 = private constant [9 x i8] c"shl65.31\00"
@name32 = private constant [9 x i8] c"shl65.32\00"
@name33 = private constant [10 x i8] c"lshr65.33\00"
@name34 = private constant [10 x i8] c"lshr65.34\00"
@name35 = private constant [10 x i8] c"lshr65.35\00"
@name36 = private constant [10 x i8] c"lshr65.36\00"
@name37 = private constant [10 x i8] c"lshr65.37\00"
@name38 = private constant [10 x i8] c"lshr65.38\00"
@name39 = private constant [10 x i8] c"lshr65.39\00"
@name40 = private constant [10 x i8] c"lshr65.40\00"
@name41 = private constant [10 x i8] c"lshr65.41\00"
@name42 = private constant [10 x i8] c"lshr65.42\00"
@name43 = private constant [10 x i8] c"lshr65.43\00"
@name44 = private constant [10 x i8] c"lshr65.44\00"
@name45 = private constant [10 x i8] c"lshr65.45\00"
@name46 = private constant [10 x i8] c"lshr65.46\00"
@name47 = private constant [10 x i8] c"lshr65.47\00"
@name48 = private constant [10 x i8] c"ashr65.48\00"
@name49 = private constant [10 x i8] c"ashr65.49\00"
@name50 = private constant [10 x i8] c"ashr65.50\00"
@name51 = private constant [10 x i8] c"ashr65.51\00"
@name52 = private constant [10 x i8] c"ashr65.52\00"
@name53 = private constant [10 x i8] c"ashr65.53\00"
@name54 = private constant [10 x i8] c"ashr65.54\00"
@name55 = private constant [10 x i8] c"ashr65.55\00"
@name56 = private constant [10 x i8] c"ashr65.56\00"
@name57 = private constant [10 x i8] c"ashr65.57\00"
@name58 = private constant [10 x i8] c"ashr65.58\00"
@name59 = private constant [10 x i8] c"ashr65.59\00"
@name60 = private constant [10 x i8] c"ashr65.60\00"
@name61 = private constant [10 x i8] c"ashr65.61\00"
@name62 = private constant [10 x i8] c"ashr65.62\00"
@name63 = private constant [9 x i8] c"slt65.63\00"
@name64 = private constant [9 x i8] c"slt65.64\00"
@name65 = private constant [9 x i8] c"slt65.65\00"
@name66 = private constant [9 x i8] c"slt65.66\00"
@name67 = private constant [9 x i8] c"sle65.67\00"
@name68 = private constant [9 x i8] c"sle65.68\00"
@name69 = private constant [9 x i8] c"sle65.69\00"
@name70 = private constant [9 x i8] c"sle65.70\00"
@name71 = private constant [9 x i8] c"sgt65.71\00"
@name72 = private constant [9 x i8] c"sgt65.72\00"
@name73 = private constant [9 x i8] c"sgt65.73\00"
@name74 = private constant [9 x i8] c"sgt65.74\00"
@name75 = private constant [9 x i8] c"sge65.75\00"
@name76 = private constant [9 x i8] c"sge65.76\00"
@name77 = private constant [9 x i8] c"sge65.77\00"
@name78 = private constant [9 x i8] c"sge65.78\00"
@name79 = private constant [9 x i8] c"ult65.79\00"
@name80 = private constant [9 x i8] c"ult65.80\00"
@name81 = private constant [9 x i8] c"ult65.81\00"
@name82 = private constant [9 x i8] c"ult65.82\00"
@name83 = private constant [9 x i8] c"ule65.83\00"
@name84 = private constant [9 x i8] c"ule65.84\00"
@name85 = private constant [9 x i8] c"ule65.85\00"
@name86 = private constant [9 x i8] c"ule65.86\00"
@name87 = private constant [9 x i8] c"ugt65.87\00"
@name88 = private constant [9 x i8] c"ugt65.88\00"
@name89 = private constant [9 x i8] c"ugt65.89\00"
@name90 = private constant [9 x i8] c"ugt65.90\00"
@name91 = private constant [9 x i8] c"uge65.91\00"
@name92 = private constant [9 x i8] c"uge65.92\00"
@name93 = private constant [9 x i8] c"uge65.93\00"
@name94 = private constant [9 x i8] c"uge65.94\00"
@name95 = private constant [8 x i8] c"eq65.95\00"
@name96 = private constant [8 x i8] c"eq65.96\00"
@name97 = private constant [8 x i8] c"eq65.97\00"
@name98 = private constant [8 x i8] c"eq65.98\00"
@name99 = private constant [8 x i8] c"ne65.99\00"
@name100 = private constant [9 x i8] c"ne65.100\00"
@name101 = private constant [9 x i8] c"ne65.101\00"
@name102 = private constant [9 x i8] c"ne65.102\00"
@name103 = private constant [11 x i8] c"zext65.103\00"
@name104 = private constant [11 x i8] c"zext65.104\00"
@name105 = private constant [11 x i8] c"zext65.105\00"
@name106 = private constant [11 x i8] c"zext65.106\00"
@name107 = private constant [11 x i8] c"sext65.107\00"
@name108 = private constant [11 x i8] c"sext65.108\00"
@name109 = private constant [11 x i8] c"sext65.109\00"
@name110 = private constant [11 x i8] c"sext65.110\00"
@name111 = private constant [12 x i8] c"trunc65.111\00"
@name112 = private constant [12 x i8] c"stack65.112\00"
@name113 = private constant [12 x i8] c"relay65.113\00"
@name114 = private constant [10 x i8] c"add80.114\00"
@name115 = private constant [10 x i8] c"add80.115\00"
@name116 = private constant [10 x i8] c"add80.116\00"
@name117 = private constant [10 x i8] c"add80.117\00"
@name118 = private constant [10 x i8] c"add80.118\00"
@name119 = private constant [10 x i8] c"add80.119\00"
@name120 = private constant [10 x i8] c"sub80.120\00"
@name121 = private constant [10 x i8] c"sub80.121\00"
@name122 = private constant [10 x i8] c"sub80.122\00"
@name123 = private constant [10 x i8] c"sub80.123\00"
@name124 = private constant [10 x i8] c"sub80.124\00"
@name125 = private constant [10 x i8] c"sub80.125\00"
@name126 = private constant [10 x i8] c"mul80.126\00"
@name127 = private constant [10 x i8] c"mul80.127\00"
@name128 = private constant [10 x i8] c"mul80.128\00"
@name129 = private constant [10 x i8] c"mul80.129\00"
@name130 = private constant [10 x i8] c"mul80.130\00"
@name131 = private constant [10 x i8] c"mul80.131\00"
@name132 = private constant [10 x i8] c"shl80.132\00"
@name133 = private constant [10 x i8] c"shl80.133\00"
@name134 = private constant [10 x i8] c"shl80.134\00"
@name135 = private constant [10 x i8] c"shl80.135\00"
@name136 = private constant [10 x i8] c"shl80.136\00"
@name137 = private constant [10 x i8] c"shl80.137\00"
@name138 = private constant [10 x i8] c"shl80.138\00"
@name139 = private constant [10 x i8] c"shl80.139\00"
@name140 = private constant [10 x i8] c"shl80.140\00"
@name141 = private constant [10 x i8] c"shl80.141\00"
@name142 = private constant [10 x i8] c"shl80.142\00"
@name143 = private constant [10 x i8] c"shl80.143\00"
@name144 = private constant [10 x i8] c"shl80.144\00"
@name145 = private constant [10 x i8] c"shl80.145\00"
@name146 = private constant [10 x i8] c"shl80.146\00"
@name147 = private constant [11 x i8] c"lshr80.147\00"
@name148 = private constant [11 x i8] c"lshr80.148\00"
@name149 = private constant [11 x i8] c"lshr80.149\00"
@name150 = private constant [11 x i8] c"lshr80.150\00"
@name151 = private constant [11 x i8] c"lshr80.151\00"
@name152 = private constant [11 x i8] c"lshr80.152\00"
@name153 = private constant [11 x i8] c"lshr80.153\00"
@name154 = private constant [11 x i8] c"lshr80.154\00"
@name155 = private constant [11 x i8] c"lshr80.155\00"
@name156 = private constant [11 x i8] c"lshr80.156\00"
@name157 = private constant [11 x i8] c"lshr80.157\00"
@name158 = private constant [11 x i8] c"lshr80.158\00"
@name159 = private constant [11 x i8] c"lshr80.159\00"
@name160 = private constant [11 x i8] c"lshr80.160\00"
@name161 = private constant [11 x i8] c"lshr80.161\00"
@name162 = private constant [11 x i8] c"ashr80.162\00"
@name163 = private constant [11 x i8] c"ashr80.163\00"
@name164 = private constant [11 x i8] c"ashr80.164\00"
@name165 = private constant [11 x i8] c"ashr80.165\00"
@name166 = private constant [11 x i8] c"ashr80.166\00"
@name167 = private constant [11 x i8] c"ashr80.167\00"
@name168 = private constant [11 x i8] c"ashr80.168\00"
@name169 = private constant [11 x i8] c"ashr80.169\00"
@name170 = private constant [11 x i8] c"ashr80.170\00"
@name171 = private constant [11 x i8] c"ashr80.171\00"
@name172 = private constant [11 x i8] c"ashr80.172\00"
@name173 = private constant [11 x i8] c"ashr80.173\00"
@name174 = private constant [11 x i8] c"ashr80.174\00"
@name175 = private constant [11 x i8] c"ashr80.175\00"
@name176 = private constant [11 x i8] c"ashr80.176\00"
@name177 = private constant [10 x i8] c"slt80.177\00"
@name178 = private constant [10 x i8] c"slt80.178\00"
@name179 = private constant [10 x i8] c"slt80.179\00"
@name180 = private constant [10 x i8] c"slt80.180\00"
@name181 = private constant [10 x i8] c"sle80.181\00"
@name182 = private constant [10 x i8] c"sle80.182\00"
@name183 = private constant [10 x i8] c"sle80.183\00"
@name184 = private constant [10 x i8] c"sle80.184\00"
@name185 = private constant [10 x i8] c"sgt80.185\00"
@name186 = private constant [10 x i8] c"sgt80.186\00"
@name187 = private constant [10 x i8] c"sgt80.187\00"
@name188 = private constant [10 x i8] c"sgt80.188\00"
@name189 = private constant [10 x i8] c"sge80.189\00"
@name190 = private constant [10 x i8] c"sge80.190\00"
@name191 = private constant [10 x i8] c"sge80.191\00"
@name192 = private constant [10 x i8] c"sge80.192\00"
@name193 = private constant [10 x i8] c"ult80.193\00"
@name194 = private constant [10 x i8] c"ult80.194\00"
@name195 = private constant [10 x i8] c"ult80.195\00"
@name196 = private constant [10 x i8] c"ult80.196\00"
@name197 = private constant [10 x i8] c"ule80.197\00"
@name198 = private constant [10 x i8] c"ule80.198\00"
@name199 = private constant [10 x i8] c"ule80.199\00"
@name200 = private constant [10 x i8] c"ule80.200\00"
@name201 = private constant [10 x i8] c"ugt80.201\00"
@name202 = private constant [10 x i8] c"ugt80.202\00"
@name203 = private constant [10 x i8] c"ugt80.203\00"
@name204 = private constant [10 x i8] c"ugt80.204\00"
@name205 = private constant [10 x i8] c"uge80.205\00"
@name206 = private constant [10 x i8] c"uge80.206\00"
@name207 = private constant [10 x i8] c"uge80.207\00"
@name208 = private constant [10 x i8] c"uge80.208\00"
@name209 = private constant [9 x i8] c"eq80.209\00"
@name210 = private constant [9 x i8] c"eq80.210\00"
@name211 = private constant [9 x i8] c"eq80.211\00"
@name212 = private constant [9 x i8] c"eq80.212\00"
@name213 = private constant [9 x i8] c"ne80.213\00"
@name214 = private constant [9 x i8] c"ne80.214\00"
@name215 = private constant [9 x i8] c"ne80.215\00"
@name216 = private constant [9 x i8] c"ne80.216\00"
@name217 = private constant [11 x i8] c"zext80.217\00"
@name218 = private constant [11 x i8] c"zext80.218\00"
@name219 = private constant [11 x i8] c"zext80.219\00"
@name220 = private constant [11 x i8] c"zext80.220\00"
@name221 = private constant [11 x i8] c"sext80.221\00"
@name222 = private constant [11 x i8] c"sext80.222\00"
@name223 = private constant [11 x i8] c"sext80.223\00"
@name224 = private constant [11 x i8] c"sext80.224\00"
@name225 = private constant [12 x i8] c"trunc80.225\00"
@name226 = private constant [12 x i8] c"stack80.226\00"
@name227 = private constant [12 x i8] c"relay80.227\00"
@name228 = private constant [10 x i8] c"add96.228\00"
@name229 = private constant [10 x i8] c"add96.229\00"
@name230 = private constant [10 x i8] c"add96.230\00"
@name231 = private constant [10 x i8] c"add96.231\00"
@name232 = private constant [10 x i8] c"add96.232\00"
@name233 = private constant [10 x i8] c"add96.233\00"
@name234 = private constant [10 x i8] c"sub96.234\00"
@name235 = private constant [10 x i8] c"sub96.235\00"
@name236 = private constant [10 x i8] c"sub96.236\00"
@name237 = private constant [10 x i8] c"sub96.237\00"
@name238 = private constant [10 x i8] c"sub96.238\00"
@name239 = private constant [10 x i8] c"sub96.239\00"
@name240 = private constant [10 x i8] c"mul96.240\00"
@name241 = private constant [10 x i8] c"mul96.241\00"
@name242 = private constant [10 x i8] c"mul96.242\00"
@name243 = private constant [10 x i8] c"mul96.243\00"
@name244 = private constant [10 x i8] c"mul96.244\00"
@name245 = private constant [10 x i8] c"mul96.245\00"
@name246 = private constant [10 x i8] c"shl96.246\00"
@name247 = private constant [10 x i8] c"shl96.247\00"
@name248 = private constant [10 x i8] c"shl96.248\00"
@name249 = private constant [10 x i8] c"shl96.249\00"
@name250 = private constant [10 x i8] c"shl96.250\00"
@name251 = private constant [10 x i8] c"shl96.251\00"
@name252 = private constant [10 x i8] c"shl96.252\00"
@name253 = private constant [10 x i8] c"shl96.253\00"
@name254 = private constant [10 x i8] c"shl96.254\00"
@name255 = private constant [10 x i8] c"shl96.255\00"
@name256 = private constant [10 x i8] c"shl96.256\00"
@name257 = private constant [10 x i8] c"shl96.257\00"
@name258 = private constant [10 x i8] c"shl96.258\00"
@name259 = private constant [10 x i8] c"shl96.259\00"
@name260 = private constant [10 x i8] c"shl96.260\00"
@name261 = private constant [11 x i8] c"lshr96.261\00"
@name262 = private constant [11 x i8] c"lshr96.262\00"
@name263 = private constant [11 x i8] c"lshr96.263\00"
@name264 = private constant [11 x i8] c"lshr96.264\00"
@name265 = private constant [11 x i8] c"lshr96.265\00"
@name266 = private constant [11 x i8] c"lshr96.266\00"
@name267 = private constant [11 x i8] c"lshr96.267\00"
@name268 = private constant [11 x i8] c"lshr96.268\00"
@name269 = private constant [11 x i8] c"lshr96.269\00"
@name270 = private constant [11 x i8] c"lshr96.270\00"
@name271 = private constant [11 x i8] c"lshr96.271\00"
@name272 = private constant [11 x i8] c"lshr96.272\00"
@name273 = private constant [11 x i8] c"lshr96.273\00"
@name274 = private constant [11 x i8] c"lshr96.274\00"
@name275 = private constant [11 x i8] c"lshr96.275\00"
@name276 = private constant [11 x i8] c"ashr96.276\00"
@name277 = private constant [11 x i8] c"ashr96.277\00"
@name278 = private constant [11 x i8] c"ashr96.278\00"
@name279 = private constant [11 x i8] c"ashr96.279\00"
@name280 = private constant [11 x i8] c"ashr96.280\00"
@name281 = private constant [11 x i8] c"ashr96.281\00"
@name282 = private constant [11 x i8] c"ashr96.282\00"
@name283 = private constant [11 x i8] c"ashr96.283\00"
@name284 = private constant [11 x i8] c"ashr96.284\00"
@name285 = private constant [11 x i8] c"ashr96.285\00"
@name286 = private constant [11 x i8] c"ashr96.286\00"
@name287 = private constant [11 x i8] c"ashr96.287\00"
@name288 = private constant [11 x i8] c"ashr96.288\00"
@name289 = private constant [11 x i8] c"ashr96.289\00"
@name290 = private constant [11 x i8] c"ashr96.290\00"
@name291 = private constant [10 x i8] c"slt96.291\00"
@name292 = private constant [10 x i8] c"slt96.292\00"
@name293 = private constant [10 x i8] c"slt96.293\00"
@name294 = private constant [10 x i8] c"slt96.294\00"
@name295 = private constant [10 x i8] c"sle96.295\00"
@name296 = private constant [10 x i8] c"sle96.296\00"
@name297 = private constant [10 x i8] c"sle96.297\00"
@name298 = private constant [10 x i8] c"sle96.298\00"
@name299 = private constant [10 x i8] c"sgt96.299\00"
@name300 = private constant [10 x i8] c"sgt96.300\00"
@name301 = private constant [10 x i8] c"sgt96.301\00"
@name302 = private constant [10 x i8] c"sgt96.302\00"
@name303 = private constant [10 x i8] c"sge96.303\00"
@name304 = private constant [10 x i8] c"sge96.304\00"
@name305 = private constant [10 x i8] c"sge96.305\00"
@name306 = private constant [10 x i8] c"sge96.306\00"
@name307 = private constant [10 x i8] c"ult96.307\00"
@name308 = private constant [10 x i8] c"ult96.308\00"
@name309 = private constant [10 x i8] c"ult96.309\00"
@name310 = private constant [10 x i8] c"ult96.310\00"
@name311 = private constant [10 x i8] c"ule96.311\00"
@name312 = private constant [10 x i8] c"ule96.312\00"
@name313 = private constant [10 x i8] c"ule96.313\00"
@name314 = private constant [10 x i8] c"ule96.314\00"
@name315 = private constant [10 x i8] c"ugt96.315\00"
@name316 = private constant [10 x i8] c"ugt96.316\00"
@name317 = private constant [10 x i8] c"ugt96.317\00"
@name318 = private constant [10 x i8] c"ugt96.318\00"
@name319 = private constant [10 x i8] c"uge96.319\00"
@name320 = private constant [10 x i8] c"uge96.320\00"
@name321 = private constant [10 x i8] c"uge96.321\00"
@name322 = private constant [10 x i8] c"uge96.322\00"
@name323 = private constant [9 x i8] c"eq96.323\00"
@name324 = private constant [9 x i8] c"eq96.324\00"
@name325 = private constant [9 x i8] c"eq96.325\00"
@name326 = private constant [9 x i8] c"eq96.326\00"
@name327 = private constant [9 x i8] c"ne96.327\00"
@name328 = private constant [9 x i8] c"ne96.328\00"
@name329 = private constant [9 x i8] c"ne96.329\00"
@name330 = private constant [9 x i8] c"ne96.330\00"
@name331 = private constant [11 x i8] c"zext96.331\00"
@name332 = private constant [11 x i8] c"zext96.332\00"
@name333 = private constant [11 x i8] c"zext96.333\00"
@name334 = private constant [11 x i8] c"zext96.334\00"
@name335 = private constant [11 x i8] c"sext96.335\00"
@name336 = private constant [11 x i8] c"sext96.336\00"
@name337 = private constant [11 x i8] c"sext96.337\00"
@name338 = private constant [11 x i8] c"sext96.338\00"
@name339 = private constant [12 x i8] c"trunc96.339\00"
@name340 = private constant [12 x i8] c"stack96.340\00"
@name341 = private constant [12 x i8] c"relay96.341\00"
@name342 = private constant [11 x i8] c"add127.342\00"
@name343 = private constant [11 x i8] c"add127.343\00"
@name344 = private constant [11 x i8] c"add127.344\00"
@name345 = private constant [11 x i8] c"add127.345\00"
@name346 = private constant [11 x i8] c"add127.346\00"
@name347 = private constant [11 x i8] c"add127.347\00"
@name348 = private constant [11 x i8] c"sub127.348\00"
@name349 = private constant [11 x i8] c"sub127.349\00"
@name350 = private constant [11 x i8] c"sub127.350\00"
@name351 = private constant [11 x i8] c"sub127.351\00"
@name352 = private constant [11 x i8] c"sub127.352\00"
@name353 = private constant [11 x i8] c"sub127.353\00"
@name354 = private constant [11 x i8] c"mul127.354\00"
@name355 = private constant [11 x i8] c"mul127.355\00"
@name356 = private constant [11 x i8] c"mul127.356\00"
@name357 = private constant [11 x i8] c"mul127.357\00"
@name358 = private constant [11 x i8] c"mul127.358\00"
@name359 = private constant [11 x i8] c"mul127.359\00"
@name360 = private constant [11 x i8] c"shl127.360\00"
@name361 = private constant [11 x i8] c"shl127.361\00"
@name362 = private constant [11 x i8] c"shl127.362\00"
@name363 = private constant [11 x i8] c"shl127.363\00"
@name364 = private constant [11 x i8] c"shl127.364\00"
@name365 = private constant [11 x i8] c"shl127.365\00"
@name366 = private constant [11 x i8] c"shl127.366\00"
@name367 = private constant [11 x i8] c"shl127.367\00"
@name368 = private constant [11 x i8] c"shl127.368\00"
@name369 = private constant [11 x i8] c"shl127.369\00"
@name370 = private constant [11 x i8] c"shl127.370\00"
@name371 = private constant [11 x i8] c"shl127.371\00"
@name372 = private constant [11 x i8] c"shl127.372\00"
@name373 = private constant [11 x i8] c"shl127.373\00"
@name374 = private constant [11 x i8] c"shl127.374\00"
@name375 = private constant [12 x i8] c"lshr127.375\00"
@name376 = private constant [12 x i8] c"lshr127.376\00"
@name377 = private constant [12 x i8] c"lshr127.377\00"
@name378 = private constant [12 x i8] c"lshr127.378\00"
@name379 = private constant [12 x i8] c"lshr127.379\00"
@name380 = private constant [12 x i8] c"lshr127.380\00"
@name381 = private constant [12 x i8] c"lshr127.381\00"
@name382 = private constant [12 x i8] c"lshr127.382\00"
@name383 = private constant [12 x i8] c"lshr127.383\00"
@name384 = private constant [12 x i8] c"lshr127.384\00"
@name385 = private constant [12 x i8] c"lshr127.385\00"
@name386 = private constant [12 x i8] c"lshr127.386\00"
@name387 = private constant [12 x i8] c"lshr127.387\00"
@name388 = private constant [12 x i8] c"lshr127.388\00"
@name389 = private constant [12 x i8] c"lshr127.389\00"
@name390 = private constant [12 x i8] c"ashr127.390\00"
@name391 = private constant [12 x i8] c"ashr127.391\00"
@name392 = private constant [12 x i8] c"ashr127.392\00"
@name393 = private constant [12 x i8] c"ashr127.393\00"
@name394 = private constant [12 x i8] c"ashr127.394\00"
@name395 = private constant [12 x i8] c"ashr127.395\00"
@name396 = private constant [12 x i8] c"ashr127.396\00"
@name397 = private constant [12 x i8] c"ashr127.397\00"
@name398 = private constant [12 x i8] c"ashr127.398\00"
@name399 = private constant [12 x i8] c"ashr127.399\00"
@name400 = private constant [12 x i8] c"ashr127.400\00"
@name401 = private constant [12 x i8] c"ashr127.401\00"
@name402 = private constant [12 x i8] c"ashr127.402\00"
@name403 = private constant [12 x i8] c"ashr127.403\00"
@name404 = private constant [12 x i8] c"ashr127.404\00"
@name405 = private constant [11 x i8] c"slt127.405\00"
@name406 = private constant [11 x i8] c"slt127.406\00"
@name407 = private constant [11 x i8] c"slt127.407\00"
@name408 = private constant [11 x i8] c"slt127.408\00"
@name409 = private constant [11 x i8] c"sle127.409\00"
@name410 = private constant [11 x i8] c"sle127.410\00"
@name411 = private constant [11 x i8] c"sle127.411\00"
@name412 = private constant [11 x i8] c"sle127.412\00"
@name413 = private constant [11 x i8] c"sgt127.413\00"
@name414 = private constant [11 x i8] c"sgt127.414\00"
@name415 = private constant [11 x i8] c"sgt127.415\00"
@name416 = private constant [11 x i8] c"sgt127.416\00"
@name417 = private constant [11 x i8] c"sge127.417\00"
@name418 = private constant [11 x i8] c"sge127.418\00"
@name419 = private constant [11 x i8] c"sge127.419\00"
@name420 = private constant [11 x i8] c"sge127.420\00"
@name421 = private constant [11 x i8] c"ult127.421\00"
@name422 = private constant [11 x i8] c"ult127.422\00"
@name423 = private constant [11 x i8] c"ult127.423\00"
@name424 = private constant [11 x i8] c"ult127.424\00"
@name425 = private constant [11 x i8] c"ule127.425\00"
@name426 = private constant [11 x i8] c"ule127.426\00"
@name427 = private constant [11 x i8] c"ule127.427\00"
@name428 = private constant [11 x i8] c"ule127.428\00"
@name429 = private constant [11 x i8] c"ugt127.429\00"
@name430 = private constant [11 x i8] c"ugt127.430\00"
@name431 = private constant [11 x i8] c"ugt127.431\00"
@name432 = private constant [11 x i8] c"ugt127.432\00"
@name433 = private constant [11 x i8] c"uge127.433\00"
@name434 = private constant [11 x i8] c"uge127.434\00"
@name435 = private constant [11 x i8] c"uge127.435\00"
@name436 = private constant [11 x i8] c"uge127.436\00"
@name437 = private constant [10 x i8] c"eq127.437\00"
@name438 = private constant [10 x i8] c"eq127.438\00"
@name439 = private constant [10 x i8] c"eq127.439\00"
@name440 = private constant [10 x i8] c"eq127.440\00"
@name441 = private constant [10 x i8] c"ne127.441\00"
@name442 = private constant [10 x i8] c"ne127.442\00"
@name443 = private constant [10 x i8] c"ne127.443\00"
@name444 = private constant [10 x i8] c"ne127.444\00"
@name445 = private constant [12 x i8] c"zext127.445\00"
@name446 = private constant [12 x i8] c"zext127.446\00"
@name447 = private constant [12 x i8] c"zext127.447\00"
@name448 = private constant [12 x i8] c"zext127.448\00"
@name449 = private constant [12 x i8] c"sext127.449\00"
@name450 = private constant [12 x i8] c"sext127.450\00"
@name451 = private constant [12 x i8] c"sext127.451\00"
@name452 = private constant [12 x i8] c"sext127.452\00"
@name453 = private constant [13 x i8] c"trunc127.453\00"
@name454 = private constant [13 x i8] c"stack127.454\00"
@name455 = private constant [13 x i8] c"relay127.455\00"

declare i96 @extend65to96(i65)
declare i65 @loop65(i65, i32)
@cross = private constant [6 x i8] c"cross\00"
@loop = private constant [5 x i8] c"loop\00"
define i32 @main() {
  %cross = call i96 @extend65to96(i65 -18446744073709551615)
  %crossok = icmp eq i96 %cross, -18446744073709551615
  call void @check(i1 %crossok, ptr @cross)
  %loop = call i65 @loop65(i65 -3, i32 9)
  %loopok = icmp eq i65 %loop, 6
  call void @check(i1 %loopok, ptr @loop)
  %r0 = call i65 @add65(i65 0, i65 0)
  %ok0 = icmp eq i65 %r0, 0
  call void @check(i1 %ok0, ptr @name0)
  %r1 = call i65 @add65(i65 36893488147419103231, i65 1)
  %ok1 = icmp eq i65 %r1, 0
  call void @check(i1 %ok1, ptr @name1)
  %r2 = call i65 @add65(i65 18446744073709551615, i65 17)
  %ok2 = icmp eq i65 %r2, 18446744073709551632
  call void @check(i1 %ok2, ptr @name2)
  %r3 = call i65 @add65(i65 18446744073709551616, i65 36893488147419103231)
  %ok3 = icmp eq i65 %r3, 18446744073709551615
  call void @check(i1 %ok3, ptr @name3)
  %r4 = call i65 @add65(i65 18364758544493064720, i65 81985529216486895)
  %ok4 = icmp eq i65 %r4, 18446744073709551615
  call void @check(i1 %ok4, ptr @name4)
  %r5 = call i65 @add65(i65 36893488147419103231, i65 36893488147419103231)
  %ok5 = icmp eq i65 %r5, 36893488147419103230
  call void @check(i1 %ok5, ptr @name5)
  %r6 = call i65 @sub65(i65 0, i65 0)
  %ok6 = icmp eq i65 %r6, 0
  call void @check(i1 %ok6, ptr @name6)
  %r7 = call i65 @sub65(i65 36893488147419103231, i65 1)
  %ok7 = icmp eq i65 %r7, 36893488147419103230
  call void @check(i1 %ok7, ptr @name7)
  %r8 = call i65 @sub65(i65 18446744073709551615, i65 17)
  %ok8 = icmp eq i65 %r8, 18446744073709551598
  call void @check(i1 %ok8, ptr @name8)
  %r9 = call i65 @sub65(i65 18446744073709551616, i65 36893488147419103231)
  %ok9 = icmp eq i65 %r9, 18446744073709551617
  call void @check(i1 %ok9, ptr @name9)
  %r10 = call i65 @sub65(i65 18364758544493064720, i65 81985529216486895)
  %ok10 = icmp eq i65 %r10, 18282773015276577825
  call void @check(i1 %ok10, ptr @name10)
  %r11 = call i65 @sub65(i65 36893488147419103231, i65 36893488147419103231)
  %ok11 = icmp eq i65 %r11, 0
  call void @check(i1 %ok11, ptr @name11)
  %r12 = call i65 @mul65(i65 0, i65 0)
  %ok12 = icmp eq i65 %r12, 0
  call void @check(i1 %ok12, ptr @name12)
  %r13 = call i65 @mul65(i65 36893488147419103231, i65 1)
  %ok13 = icmp eq i65 %r13, 36893488147419103231
  call void @check(i1 %ok13, ptr @name13)
  %r14 = call i65 @mul65(i65 18446744073709551615, i65 17)
  %ok14 = icmp eq i65 %r14, 18446744073709551599
  call void @check(i1 %ok14, ptr @name14)
  %r15 = call i65 @mul65(i65 18446744073709551616, i65 36893488147419103231)
  %ok15 = icmp eq i65 %r15, 18446744073709551616
  call void @check(i1 %ok15, ptr @name15)
  %r16 = call i65 @mul65(i65 18364758544493064720, i65 81985529216486895)
  %ok16 = icmp eq i65 %r16, 2465395958572223728
  call void @check(i1 %ok16, ptr @name16)
  %r17 = call i65 @mul65(i65 36893488147419103231, i65 36893488147419103231)
  %ok17 = icmp eq i65 %r17, 1
  call void @check(i1 %ok17, ptr @name17)
  %r18 = call i65 @shl65(i65 36893488147419103231, i65 0)
  %ok18 = icmp eq i65 %r18, 36893488147419103231
  call void @check(i1 %ok18, ptr @name18)
  %r19 = call i65 @shl65(i65 36893488147419103231, i65 1)
  %ok19 = icmp eq i65 %r19, 36893488147419103230
  call void @check(i1 %ok19, ptr @name19)
  %r20 = call i65 @shl65(i65 36893488147419103231, i65 63)
  %ok20 = icmp eq i65 %r20, 27670116110564327424
  call void @check(i1 %ok20, ptr @name20)
  %r21 = call i65 @shl65(i65 36893488147419103231, i65 64)
  %ok21 = icmp eq i65 %r21, 18446744073709551616
  call void @check(i1 %ok21, ptr @name21)
  %r22 = call i65 @shl65(i65 36893488147419103231, i65 64)
  %ok22 = icmp eq i65 %r22, 18446744073709551616
  call void @check(i1 %ok22, ptr @name22)
  %r23 = call i65 @shl65(i65 18446744073709551616, i65 0)
  %ok23 = icmp eq i65 %r23, 18446744073709551616
  call void @check(i1 %ok23, ptr @name23)
  %r24 = call i65 @shl65(i65 18446744073709551616, i65 1)
  %ok24 = icmp eq i65 %r24, 0
  call void @check(i1 %ok24, ptr @name24)
  %r25 = call i65 @shl65(i65 18446744073709551616, i65 63)
  %ok25 = icmp eq i65 %r25, 0
  call void @check(i1 %ok25, ptr @name25)
  %r26 = call i65 @shl65(i65 18446744073709551616, i65 64)
  %ok26 = icmp eq i65 %r26, 0
  call void @check(i1 %ok26, ptr @name26)
  %r27 = call i65 @shl65(i65 18446744073709551616, i65 64)
  %ok27 = icmp eq i65 %r27, 0
  call void @check(i1 %ok27, ptr @name27)
  %r28 = call i65 @shl65(i65 81985529216486895, i65 0)
  %ok28 = icmp eq i65 %r28, 81985529216486895
  call void @check(i1 %ok28, ptr @name28)
  %r29 = call i65 @shl65(i65 81985529216486895, i65 1)
  %ok29 = icmp eq i65 %r29, 163971058432973790
  call void @check(i1 %ok29, ptr @name29)
  %r30 = call i65 @shl65(i65 81985529216486895, i65 63)
  %ok30 = icmp eq i65 %r30, 27670116110564327424
  call void @check(i1 %ok30, ptr @name30)
  %r31 = call i65 @shl65(i65 81985529216486895, i65 64)
  %ok31 = icmp eq i65 %r31, 18446744073709551616
  call void @check(i1 %ok31, ptr @name31)
  %r32 = call i65 @shl65(i65 81985529216486895, i65 64)
  %ok32 = icmp eq i65 %r32, 18446744073709551616
  call void @check(i1 %ok32, ptr @name32)
  %r33 = call i65 @lshr65(i65 36893488147419103231, i65 0)
  %ok33 = icmp eq i65 %r33, 36893488147419103231
  call void @check(i1 %ok33, ptr @name33)
  %r34 = call i65 @lshr65(i65 36893488147419103231, i65 1)
  %ok34 = icmp eq i65 %r34, 18446744073709551615
  call void @check(i1 %ok34, ptr @name34)
  %r35 = call i65 @lshr65(i65 36893488147419103231, i65 63)
  %ok35 = icmp eq i65 %r35, 3
  call void @check(i1 %ok35, ptr @name35)
  %r36 = call i65 @lshr65(i65 36893488147419103231, i65 64)
  %ok36 = icmp eq i65 %r36, 1
  call void @check(i1 %ok36, ptr @name36)
  %r37 = call i65 @lshr65(i65 36893488147419103231, i65 64)
  %ok37 = icmp eq i65 %r37, 1
  call void @check(i1 %ok37, ptr @name37)
  %r38 = call i65 @lshr65(i65 18446744073709551616, i65 0)
  %ok38 = icmp eq i65 %r38, 18446744073709551616
  call void @check(i1 %ok38, ptr @name38)
  %r39 = call i65 @lshr65(i65 18446744073709551616, i65 1)
  %ok39 = icmp eq i65 %r39, 9223372036854775808
  call void @check(i1 %ok39, ptr @name39)
  %r40 = call i65 @lshr65(i65 18446744073709551616, i65 63)
  %ok40 = icmp eq i65 %r40, 2
  call void @check(i1 %ok40, ptr @name40)
  %r41 = call i65 @lshr65(i65 18446744073709551616, i65 64)
  %ok41 = icmp eq i65 %r41, 1
  call void @check(i1 %ok41, ptr @name41)
  %r42 = call i65 @lshr65(i65 18446744073709551616, i65 64)
  %ok42 = icmp eq i65 %r42, 1
  call void @check(i1 %ok42, ptr @name42)
  %r43 = call i65 @lshr65(i65 81985529216486895, i65 0)
  %ok43 = icmp eq i65 %r43, 81985529216486895
  call void @check(i1 %ok43, ptr @name43)
  %r44 = call i65 @lshr65(i65 81985529216486895, i65 1)
  %ok44 = icmp eq i65 %r44, 40992764608243447
  call void @check(i1 %ok44, ptr @name44)
  %r45 = call i65 @lshr65(i65 81985529216486895, i65 63)
  %ok45 = icmp eq i65 %r45, 0
  call void @check(i1 %ok45, ptr @name45)
  %r46 = call i65 @lshr65(i65 81985529216486895, i65 64)
  %ok46 = icmp eq i65 %r46, 0
  call void @check(i1 %ok46, ptr @name46)
  %r47 = call i65 @lshr65(i65 81985529216486895, i65 64)
  %ok47 = icmp eq i65 %r47, 0
  call void @check(i1 %ok47, ptr @name47)
  %r48 = call i65 @ashr65(i65 36893488147419103231, i65 0)
  %ok48 = icmp eq i65 %r48, 36893488147419103231
  call void @check(i1 %ok48, ptr @name48)
  %r49 = call i65 @ashr65(i65 36893488147419103231, i65 1)
  %ok49 = icmp eq i65 %r49, 36893488147419103231
  call void @check(i1 %ok49, ptr @name49)
  %r50 = call i65 @ashr65(i65 36893488147419103231, i65 63)
  %ok50 = icmp eq i65 %r50, 36893488147419103231
  call void @check(i1 %ok50, ptr @name50)
  %r51 = call i65 @ashr65(i65 36893488147419103231, i65 64)
  %ok51 = icmp eq i65 %r51, 36893488147419103231
  call void @check(i1 %ok51, ptr @name51)
  %r52 = call i65 @ashr65(i65 36893488147419103231, i65 64)
  %ok52 = icmp eq i65 %r52, 36893488147419103231
  call void @check(i1 %ok52, ptr @name52)
  %r53 = call i65 @ashr65(i65 18446744073709551616, i65 0)
  %ok53 = icmp eq i65 %r53, 18446744073709551616
  call void @check(i1 %ok53, ptr @name53)
  %r54 = call i65 @ashr65(i65 18446744073709551616, i65 1)
  %ok54 = icmp eq i65 %r54, 27670116110564327424
  call void @check(i1 %ok54, ptr @name54)
  %r55 = call i65 @ashr65(i65 18446744073709551616, i65 63)
  %ok55 = icmp eq i65 %r55, 36893488147419103230
  call void @check(i1 %ok55, ptr @name55)
  %r56 = call i65 @ashr65(i65 18446744073709551616, i65 64)
  %ok56 = icmp eq i65 %r56, 36893488147419103231
  call void @check(i1 %ok56, ptr @name56)
  %r57 = call i65 @ashr65(i65 18446744073709551616, i65 64)
  %ok57 = icmp eq i65 %r57, 36893488147419103231
  call void @check(i1 %ok57, ptr @name57)
  %r58 = call i65 @ashr65(i65 81985529216486895, i65 0)
  %ok58 = icmp eq i65 %r58, 81985529216486895
  call void @check(i1 %ok58, ptr @name58)
  %r59 = call i65 @ashr65(i65 81985529216486895, i65 1)
  %ok59 = icmp eq i65 %r59, 40992764608243447
  call void @check(i1 %ok59, ptr @name59)
  %r60 = call i65 @ashr65(i65 81985529216486895, i65 63)
  %ok60 = icmp eq i65 %r60, 0
  call void @check(i1 %ok60, ptr @name60)
  %r61 = call i65 @ashr65(i65 81985529216486895, i65 64)
  %ok61 = icmp eq i65 %r61, 0
  call void @check(i1 %ok61, ptr @name61)
  %r62 = call i65 @ashr65(i65 81985529216486895, i65 64)
  %ok62 = icmp eq i65 %r62, 0
  call void @check(i1 %ok62, ptr @name62)
  %r63 = call i1 @slt65(i65 36893488147419103231, i65 0)
  %ok63 = icmp eq i1 %r63, true
  call void @check(i1 %ok63, ptr @name63)
  %r64 = call i1 @slt65(i65 18446744073709551616, i65 18446744073709551615)
  %ok64 = icmp eq i1 %r64, true
  call void @check(i1 %ok64, ptr @name64)
  %r65 = call i1 @slt65(i65 18446744073709551616, i65 18446744073709551617)
  %ok65 = icmp eq i1 %r65, true
  call void @check(i1 %ok65, ptr @name65)
  %r66 = call i1 @slt65(i65 36893488147419103231, i65 36893488147419103231)
  %ok66 = icmp eq i1 %r66, false
  call void @check(i1 %ok66, ptr @name66)
  %r67 = call i1 @sle65(i65 36893488147419103231, i65 0)
  %ok67 = icmp eq i1 %r67, true
  call void @check(i1 %ok67, ptr @name67)
  %r68 = call i1 @sle65(i65 18446744073709551616, i65 18446744073709551615)
  %ok68 = icmp eq i1 %r68, true
  call void @check(i1 %ok68, ptr @name68)
  %r69 = call i1 @sle65(i65 18446744073709551616, i65 18446744073709551617)
  %ok69 = icmp eq i1 %r69, true
  call void @check(i1 %ok69, ptr @name69)
  %r70 = call i1 @sle65(i65 36893488147419103231, i65 36893488147419103231)
  %ok70 = icmp eq i1 %r70, true
  call void @check(i1 %ok70, ptr @name70)
  %r71 = call i1 @sgt65(i65 36893488147419103231, i65 0)
  %ok71 = icmp eq i1 %r71, false
  call void @check(i1 %ok71, ptr @name71)
  %r72 = call i1 @sgt65(i65 18446744073709551616, i65 18446744073709551615)
  %ok72 = icmp eq i1 %r72, false
  call void @check(i1 %ok72, ptr @name72)
  %r73 = call i1 @sgt65(i65 18446744073709551616, i65 18446744073709551617)
  %ok73 = icmp eq i1 %r73, false
  call void @check(i1 %ok73, ptr @name73)
  %r74 = call i1 @sgt65(i65 36893488147419103231, i65 36893488147419103231)
  %ok74 = icmp eq i1 %r74, false
  call void @check(i1 %ok74, ptr @name74)
  %r75 = call i1 @sge65(i65 36893488147419103231, i65 0)
  %ok75 = icmp eq i1 %r75, false
  call void @check(i1 %ok75, ptr @name75)
  %r76 = call i1 @sge65(i65 18446744073709551616, i65 18446744073709551615)
  %ok76 = icmp eq i1 %r76, false
  call void @check(i1 %ok76, ptr @name76)
  %r77 = call i1 @sge65(i65 18446744073709551616, i65 18446744073709551617)
  %ok77 = icmp eq i1 %r77, false
  call void @check(i1 %ok77, ptr @name77)
  %r78 = call i1 @sge65(i65 36893488147419103231, i65 36893488147419103231)
  %ok78 = icmp eq i1 %r78, true
  call void @check(i1 %ok78, ptr @name78)
  %r79 = call i1 @ult65(i65 36893488147419103231, i65 0)
  %ok79 = icmp eq i1 %r79, false
  call void @check(i1 %ok79, ptr @name79)
  %r80 = call i1 @ult65(i65 18446744073709551616, i65 18446744073709551615)
  %ok80 = icmp eq i1 %r80, false
  call void @check(i1 %ok80, ptr @name80)
  %r81 = call i1 @ult65(i65 18446744073709551616, i65 18446744073709551617)
  %ok81 = icmp eq i1 %r81, true
  call void @check(i1 %ok81, ptr @name81)
  %r82 = call i1 @ult65(i65 36893488147419103231, i65 36893488147419103231)
  %ok82 = icmp eq i1 %r82, false
  call void @check(i1 %ok82, ptr @name82)
  %r83 = call i1 @ule65(i65 36893488147419103231, i65 0)
  %ok83 = icmp eq i1 %r83, false
  call void @check(i1 %ok83, ptr @name83)
  %r84 = call i1 @ule65(i65 18446744073709551616, i65 18446744073709551615)
  %ok84 = icmp eq i1 %r84, false
  call void @check(i1 %ok84, ptr @name84)
  %r85 = call i1 @ule65(i65 18446744073709551616, i65 18446744073709551617)
  %ok85 = icmp eq i1 %r85, true
  call void @check(i1 %ok85, ptr @name85)
  %r86 = call i1 @ule65(i65 36893488147419103231, i65 36893488147419103231)
  %ok86 = icmp eq i1 %r86, true
  call void @check(i1 %ok86, ptr @name86)
  %r87 = call i1 @ugt65(i65 36893488147419103231, i65 0)
  %ok87 = icmp eq i1 %r87, true
  call void @check(i1 %ok87, ptr @name87)
  %r88 = call i1 @ugt65(i65 18446744073709551616, i65 18446744073709551615)
  %ok88 = icmp eq i1 %r88, true
  call void @check(i1 %ok88, ptr @name88)
  %r89 = call i1 @ugt65(i65 18446744073709551616, i65 18446744073709551617)
  %ok89 = icmp eq i1 %r89, false
  call void @check(i1 %ok89, ptr @name89)
  %r90 = call i1 @ugt65(i65 36893488147419103231, i65 36893488147419103231)
  %ok90 = icmp eq i1 %r90, false
  call void @check(i1 %ok90, ptr @name90)
  %r91 = call i1 @uge65(i65 36893488147419103231, i65 0)
  %ok91 = icmp eq i1 %r91, true
  call void @check(i1 %ok91, ptr @name91)
  %r92 = call i1 @uge65(i65 18446744073709551616, i65 18446744073709551615)
  %ok92 = icmp eq i1 %r92, true
  call void @check(i1 %ok92, ptr @name92)
  %r93 = call i1 @uge65(i65 18446744073709551616, i65 18446744073709551617)
  %ok93 = icmp eq i1 %r93, false
  call void @check(i1 %ok93, ptr @name93)
  %r94 = call i1 @uge65(i65 36893488147419103231, i65 36893488147419103231)
  %ok94 = icmp eq i1 %r94, true
  call void @check(i1 %ok94, ptr @name94)
  %r95 = call i1 @eq65(i65 36893488147419103231, i65 0)
  %ok95 = icmp eq i1 %r95, false
  call void @check(i1 %ok95, ptr @name95)
  %r96 = call i1 @eq65(i65 18446744073709551616, i65 18446744073709551615)
  %ok96 = icmp eq i1 %r96, false
  call void @check(i1 %ok96, ptr @name96)
  %r97 = call i1 @eq65(i65 18446744073709551616, i65 18446744073709551617)
  %ok97 = icmp eq i1 %r97, false
  call void @check(i1 %ok97, ptr @name97)
  %r98 = call i1 @eq65(i65 36893488147419103231, i65 36893488147419103231)
  %ok98 = icmp eq i1 %r98, true
  call void @check(i1 %ok98, ptr @name98)
  %r99 = call i1 @ne65(i65 36893488147419103231, i65 0)
  %ok99 = icmp eq i1 %r99, true
  call void @check(i1 %ok99, ptr @name99)
  %r100 = call i1 @ne65(i65 18446744073709551616, i65 18446744073709551615)
  %ok100 = icmp eq i1 %r100, true
  call void @check(i1 %ok100, ptr @name100)
  %r101 = call i1 @ne65(i65 18446744073709551616, i65 18446744073709551617)
  %ok101 = icmp eq i1 %r101, true
  call void @check(i1 %ok101, ptr @name101)
  %r102 = call i1 @ne65(i65 36893488147419103231, i65 36893488147419103231)
  %ok102 = icmp eq i1 %r102, false
  call void @check(i1 %ok102, ptr @name102)
  %r103 = call i128 @zext65(i65 0)
  %ok103 = icmp eq i128 %r103, 0
  call void @check(i1 %ok103, ptr @name103)
  %r104 = call i128 @zext65(i65 36893488147419103231)
  %ok104 = icmp eq i128 %r104, 36893488147419103231
  call void @check(i1 %ok104, ptr @name104)
  %r105 = call i128 @zext65(i65 18446744073709551616)
  %ok105 = icmp eq i128 %r105, 18446744073709551616
  call void @check(i1 %ok105, ptr @name105)
  %r106 = call i128 @zext65(i65 18446744073709551623)
  %ok106 = icmp eq i128 %r106, 18446744073709551623
  call void @check(i1 %ok106, ptr @name106)
  %r107 = call i128 @sext65(i65 0)
  %ok107 = icmp eq i128 %r107, 0
  call void @check(i1 %ok107, ptr @name107)
  %r108 = call i128 @sext65(i65 36893488147419103231)
  %ok108 = icmp eq i128 %r108, -1
  call void @check(i1 %ok108, ptr @name108)
  %r109 = call i128 @sext65(i65 18446744073709551616)
  %ok109 = icmp eq i128 %r109, -18446744073709551616
  call void @check(i1 %ok109, ptr @name109)
  %r110 = call i128 @sext65(i65 18446744073709551623)
  %ok110 = icmp eq i128 %r110, -18446744073709551609
  call void @check(i1 %ok110, ptr @name110)
  %r111 = call i65 @trunc65(i128 -18446744073709551615)
  %ok111 = icmp eq i65 %r111, 18446744073709551617
  call void @check(i1 %ok111, ptr @name111)
  %r112 = call i65 @stack65(i64 1, i64 2, i64 3, i64 4, i64 5, i65 36893488147419103228, i64 17)
  %ok112 = icmp eq i65 %r112, 13
  call void @check(i1 %ok112, ptr @name112)
  %r113 = call i65 @relay65(i65 36893488147419103228, i64 17)
  %ok113 = icmp eq i65 %r113, 13
  call void @check(i1 %ok113, ptr @name113)
  %r114 = call i80 @add80(i80 0, i80 0)
  %ok114 = icmp eq i80 %r114, 0
  call void @check(i1 %ok114, ptr @name114)
  %r115 = call i80 @add80(i80 1208925819614629174706175, i80 1)
  %ok115 = icmp eq i80 %r115, 0
  call void @check(i1 %ok115, ptr @name115)
  %r116 = call i80 @add80(i80 604462909807314587353087, i80 17)
  %ok116 = icmp eq i80 %r116, 604462909807314587353104
  call void @check(i1 %ok116, ptr @name116)
  %r117 = call i80 @add80(i80 604462909807314587353088, i80 1208925819614629174706175)
  %ok117 = icmp eq i80 %r117, 604462909807314587353087
  call void @check(i1 %ok117, ptr @name117)
  %r118 = call i80 @add80(i80 18364758544493064720, i80 81985529216486895)
  %ok118 = icmp eq i80 %r118, 18446744073709551615
  call void @check(i1 %ok118, ptr @name118)
  %r119 = call i80 @add80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok119 = icmp eq i80 %r119, 1208925819614629174706174
  call void @check(i1 %ok119, ptr @name119)
  %r120 = call i80 @sub80(i80 0, i80 0)
  %ok120 = icmp eq i80 %r120, 0
  call void @check(i1 %ok120, ptr @name120)
  %r121 = call i80 @sub80(i80 1208925819614629174706175, i80 1)
  %ok121 = icmp eq i80 %r121, 1208925819614629174706174
  call void @check(i1 %ok121, ptr @name121)
  %r122 = call i80 @sub80(i80 604462909807314587353087, i80 17)
  %ok122 = icmp eq i80 %r122, 604462909807314587353070
  call void @check(i1 %ok122, ptr @name122)
  %r123 = call i80 @sub80(i80 604462909807314587353088, i80 1208925819614629174706175)
  %ok123 = icmp eq i80 %r123, 604462909807314587353089
  call void @check(i1 %ok123, ptr @name123)
  %r124 = call i80 @sub80(i80 18364758544493064720, i80 81985529216486895)
  %ok124 = icmp eq i80 %r124, 18282773015276577825
  call void @check(i1 %ok124, ptr @name124)
  %r125 = call i80 @sub80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok125 = icmp eq i80 %r125, 0
  call void @check(i1 %ok125, ptr @name125)
  %r126 = call i80 @mul80(i80 0, i80 0)
  %ok126 = icmp eq i80 %r126, 0
  call void @check(i1 %ok126, ptr @name126)
  %r127 = call i80 @mul80(i80 1208925819614629174706175, i80 1)
  %ok127 = icmp eq i80 %r127, 1208925819614629174706175
  call void @check(i1 %ok127, ptr @name127)
  %r128 = call i80 @mul80(i80 604462909807314587353087, i80 17)
  %ok128 = icmp eq i80 %r128, 604462909807314587353071
  call void @check(i1 %ok128, ptr @name128)
  %r129 = call i80 @mul80(i80 604462909807314587353088, i80 1208925819614629174706175)
  %ok129 = icmp eq i80 %r129, 604462909807314587353088
  call void @check(i1 %ok129, ptr @name129)
  %r130 = call i80 @mul80(i80 18364758544493064720, i80 81985529216486895)
  %ok130 = icmp eq i80 %r130, 1016528744321797123575024
  call void @check(i1 %ok130, ptr @name130)
  %r131 = call i80 @mul80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok131 = icmp eq i80 %r131, 1
  call void @check(i1 %ok131, ptr @name131)
  %r132 = call i80 @shl80(i80 1208925819614629174706175, i80 0)
  %ok132 = icmp eq i80 %r132, 1208925819614629174706175
  call void @check(i1 %ok132, ptr @name132)
  %r133 = call i80 @shl80(i80 1208925819614629174706175, i80 1)
  %ok133 = icmp eq i80 %r133, 1208925819614629174706174
  call void @check(i1 %ok133, ptr @name133)
  %r134 = call i80 @shl80(i80 1208925819614629174706175, i80 63)
  %ok134 = icmp eq i80 %r134, 1208916596242592319930368
  call void @check(i1 %ok134, ptr @name134)
  %r135 = call i80 @shl80(i80 1208925819614629174706175, i80 64)
  %ok135 = icmp eq i80 %r135, 1208907372870555465154560
  call void @check(i1 %ok135, ptr @name135)
  %r136 = call i80 @shl80(i80 1208925819614629174706175, i80 79)
  %ok136 = icmp eq i80 %r136, 604462909807314587353088
  call void @check(i1 %ok136, ptr @name136)
  %r137 = call i80 @shl80(i80 604462909807314587353088, i80 0)
  %ok137 = icmp eq i80 %r137, 604462909807314587353088
  call void @check(i1 %ok137, ptr @name137)
  %r138 = call i80 @shl80(i80 604462909807314587353088, i80 1)
  %ok138 = icmp eq i80 %r138, 0
  call void @check(i1 %ok138, ptr @name138)
  %r139 = call i80 @shl80(i80 604462909807314587353088, i80 63)
  %ok139 = icmp eq i80 %r139, 0
  call void @check(i1 %ok139, ptr @name139)
  %r140 = call i80 @shl80(i80 604462909807314587353088, i80 64)
  %ok140 = icmp eq i80 %r140, 0
  call void @check(i1 %ok140, ptr @name140)
  %r141 = call i80 @shl80(i80 604462909807314587353088, i80 79)
  %ok141 = icmp eq i80 %r141, 0
  call void @check(i1 %ok141, ptr @name141)
  %r142 = call i80 @shl80(i80 81985529216486895, i80 0)
  %ok142 = icmp eq i80 %r142, 81985529216486895
  call void @check(i1 %ok142, ptr @name142)
  %r143 = call i80 @shl80(i80 81985529216486895, i80 1)
  %ok143 = icmp eq i80 %r143, 163971058432973790
  call void @check(i1 %ok143, ptr @name143)
  %r144 = call i80 @shl80(i80 81985529216486895, i80 63)
  %ok144 = icmp eq i80 %r144, 1090709860218261513175040
  call void @check(i1 %ok144, ptr @name144)
  %r145 = call i80 @shl80(i80 81985529216486895, i80 64)
  %ok145 = icmp eq i80 %r145, 972493900821893851643904
  call void @check(i1 %ok145, ptr @name145)
  %r146 = call i80 @shl80(i80 81985529216486895, i80 79)
  %ok146 = icmp eq i80 %r146, 604462909807314587353088
  call void @check(i1 %ok146, ptr @name146)
  %r147 = call i80 @lshr80(i80 1208925819614629174706175, i80 0)
  %ok147 = icmp eq i80 %r147, 1208925819614629174706175
  call void @check(i1 %ok147, ptr @name147)
  %r148 = call i80 @lshr80(i80 1208925819614629174706175, i80 1)
  %ok148 = icmp eq i80 %r148, 604462909807314587353087
  call void @check(i1 %ok148, ptr @name148)
  %r149 = call i80 @lshr80(i80 1208925819614629174706175, i80 63)
  %ok149 = icmp eq i80 %r149, 131071
  call void @check(i1 %ok149, ptr @name149)
  %r150 = call i80 @lshr80(i80 1208925819614629174706175, i80 64)
  %ok150 = icmp eq i80 %r150, 65535
  call void @check(i1 %ok150, ptr @name150)
  %r151 = call i80 @lshr80(i80 1208925819614629174706175, i80 79)
  %ok151 = icmp eq i80 %r151, 1
  call void @check(i1 %ok151, ptr @name151)
  %r152 = call i80 @lshr80(i80 604462909807314587353088, i80 0)
  %ok152 = icmp eq i80 %r152, 604462909807314587353088
  call void @check(i1 %ok152, ptr @name152)
  %r153 = call i80 @lshr80(i80 604462909807314587353088, i80 1)
  %ok153 = icmp eq i80 %r153, 302231454903657293676544
  call void @check(i1 %ok153, ptr @name153)
  %r154 = call i80 @lshr80(i80 604462909807314587353088, i80 63)
  %ok154 = icmp eq i80 %r154, 65536
  call void @check(i1 %ok154, ptr @name154)
  %r155 = call i80 @lshr80(i80 604462909807314587353088, i80 64)
  %ok155 = icmp eq i80 %r155, 32768
  call void @check(i1 %ok155, ptr @name155)
  %r156 = call i80 @lshr80(i80 604462909807314587353088, i80 79)
  %ok156 = icmp eq i80 %r156, 1
  call void @check(i1 %ok156, ptr @name156)
  %r157 = call i80 @lshr80(i80 81985529216486895, i80 0)
  %ok157 = icmp eq i80 %r157, 81985529216486895
  call void @check(i1 %ok157, ptr @name157)
  %r158 = call i80 @lshr80(i80 81985529216486895, i80 1)
  %ok158 = icmp eq i80 %r158, 40992764608243447
  call void @check(i1 %ok158, ptr @name158)
  %r159 = call i80 @lshr80(i80 81985529216486895, i80 63)
  %ok159 = icmp eq i80 %r159, 0
  call void @check(i1 %ok159, ptr @name159)
  %r160 = call i80 @lshr80(i80 81985529216486895, i80 64)
  %ok160 = icmp eq i80 %r160, 0
  call void @check(i1 %ok160, ptr @name160)
  %r161 = call i80 @lshr80(i80 81985529216486895, i80 79)
  %ok161 = icmp eq i80 %r161, 0
  call void @check(i1 %ok161, ptr @name161)
  %r162 = call i80 @ashr80(i80 1208925819614629174706175, i80 0)
  %ok162 = icmp eq i80 %r162, 1208925819614629174706175
  call void @check(i1 %ok162, ptr @name162)
  %r163 = call i80 @ashr80(i80 1208925819614629174706175, i80 1)
  %ok163 = icmp eq i80 %r163, 1208925819614629174706175
  call void @check(i1 %ok163, ptr @name163)
  %r164 = call i80 @ashr80(i80 1208925819614629174706175, i80 63)
  %ok164 = icmp eq i80 %r164, 1208925819614629174706175
  call void @check(i1 %ok164, ptr @name164)
  %r165 = call i80 @ashr80(i80 1208925819614629174706175, i80 64)
  %ok165 = icmp eq i80 %r165, 1208925819614629174706175
  call void @check(i1 %ok165, ptr @name165)
  %r166 = call i80 @ashr80(i80 1208925819614629174706175, i80 79)
  %ok166 = icmp eq i80 %r166, 1208925819614629174706175
  call void @check(i1 %ok166, ptr @name166)
  %r167 = call i80 @ashr80(i80 604462909807314587353088, i80 0)
  %ok167 = icmp eq i80 %r167, 604462909807314587353088
  call void @check(i1 %ok167, ptr @name167)
  %r168 = call i80 @ashr80(i80 604462909807314587353088, i80 1)
  %ok168 = icmp eq i80 %r168, 906694364710971881029632
  call void @check(i1 %ok168, ptr @name168)
  %r169 = call i80 @ashr80(i80 604462909807314587353088, i80 63)
  %ok169 = icmp eq i80 %r169, 1208925819614629174640640
  call void @check(i1 %ok169, ptr @name169)
  %r170 = call i80 @ashr80(i80 604462909807314587353088, i80 64)
  %ok170 = icmp eq i80 %r170, 1208925819614629174673408
  call void @check(i1 %ok170, ptr @name170)
  %r171 = call i80 @ashr80(i80 604462909807314587353088, i80 79)
  %ok171 = icmp eq i80 %r171, 1208925819614629174706175
  call void @check(i1 %ok171, ptr @name171)
  %r172 = call i80 @ashr80(i80 81985529216486895, i80 0)
  %ok172 = icmp eq i80 %r172, 81985529216486895
  call void @check(i1 %ok172, ptr @name172)
  %r173 = call i80 @ashr80(i80 81985529216486895, i80 1)
  %ok173 = icmp eq i80 %r173, 40992764608243447
  call void @check(i1 %ok173, ptr @name173)
  %r174 = call i80 @ashr80(i80 81985529216486895, i80 63)
  %ok174 = icmp eq i80 %r174, 0
  call void @check(i1 %ok174, ptr @name174)
  %r175 = call i80 @ashr80(i80 81985529216486895, i80 64)
  %ok175 = icmp eq i80 %r175, 0
  call void @check(i1 %ok175, ptr @name175)
  %r176 = call i80 @ashr80(i80 81985529216486895, i80 79)
  %ok176 = icmp eq i80 %r176, 0
  call void @check(i1 %ok176, ptr @name176)
  %r177 = call i1 @slt80(i80 1208925819614629174706175, i80 0)
  %ok177 = icmp eq i1 %r177, true
  call void @check(i1 %ok177, ptr @name177)
  %r178 = call i1 @slt80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok178 = icmp eq i1 %r178, true
  call void @check(i1 %ok178, ptr @name178)
  %r179 = call i1 @slt80(i80 18446744073709551616, i80 18446744073709551617)
  %ok179 = icmp eq i1 %r179, true
  call void @check(i1 %ok179, ptr @name179)
  %r180 = call i1 @slt80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok180 = icmp eq i1 %r180, false
  call void @check(i1 %ok180, ptr @name180)
  %r181 = call i1 @sle80(i80 1208925819614629174706175, i80 0)
  %ok181 = icmp eq i1 %r181, true
  call void @check(i1 %ok181, ptr @name181)
  %r182 = call i1 @sle80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok182 = icmp eq i1 %r182, true
  call void @check(i1 %ok182, ptr @name182)
  %r183 = call i1 @sle80(i80 18446744073709551616, i80 18446744073709551617)
  %ok183 = icmp eq i1 %r183, true
  call void @check(i1 %ok183, ptr @name183)
  %r184 = call i1 @sle80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok184 = icmp eq i1 %r184, true
  call void @check(i1 %ok184, ptr @name184)
  %r185 = call i1 @sgt80(i80 1208925819614629174706175, i80 0)
  %ok185 = icmp eq i1 %r185, false
  call void @check(i1 %ok185, ptr @name185)
  %r186 = call i1 @sgt80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok186 = icmp eq i1 %r186, false
  call void @check(i1 %ok186, ptr @name186)
  %r187 = call i1 @sgt80(i80 18446744073709551616, i80 18446744073709551617)
  %ok187 = icmp eq i1 %r187, false
  call void @check(i1 %ok187, ptr @name187)
  %r188 = call i1 @sgt80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok188 = icmp eq i1 %r188, false
  call void @check(i1 %ok188, ptr @name188)
  %r189 = call i1 @sge80(i80 1208925819614629174706175, i80 0)
  %ok189 = icmp eq i1 %r189, false
  call void @check(i1 %ok189, ptr @name189)
  %r190 = call i1 @sge80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok190 = icmp eq i1 %r190, false
  call void @check(i1 %ok190, ptr @name190)
  %r191 = call i1 @sge80(i80 18446744073709551616, i80 18446744073709551617)
  %ok191 = icmp eq i1 %r191, false
  call void @check(i1 %ok191, ptr @name191)
  %r192 = call i1 @sge80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok192 = icmp eq i1 %r192, true
  call void @check(i1 %ok192, ptr @name192)
  %r193 = call i1 @ult80(i80 1208925819614629174706175, i80 0)
  %ok193 = icmp eq i1 %r193, false
  call void @check(i1 %ok193, ptr @name193)
  %r194 = call i1 @ult80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok194 = icmp eq i1 %r194, false
  call void @check(i1 %ok194, ptr @name194)
  %r195 = call i1 @ult80(i80 18446744073709551616, i80 18446744073709551617)
  %ok195 = icmp eq i1 %r195, true
  call void @check(i1 %ok195, ptr @name195)
  %r196 = call i1 @ult80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok196 = icmp eq i1 %r196, false
  call void @check(i1 %ok196, ptr @name196)
  %r197 = call i1 @ule80(i80 1208925819614629174706175, i80 0)
  %ok197 = icmp eq i1 %r197, false
  call void @check(i1 %ok197, ptr @name197)
  %r198 = call i1 @ule80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok198 = icmp eq i1 %r198, false
  call void @check(i1 %ok198, ptr @name198)
  %r199 = call i1 @ule80(i80 18446744073709551616, i80 18446744073709551617)
  %ok199 = icmp eq i1 %r199, true
  call void @check(i1 %ok199, ptr @name199)
  %r200 = call i1 @ule80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok200 = icmp eq i1 %r200, true
  call void @check(i1 %ok200, ptr @name200)
  %r201 = call i1 @ugt80(i80 1208925819614629174706175, i80 0)
  %ok201 = icmp eq i1 %r201, true
  call void @check(i1 %ok201, ptr @name201)
  %r202 = call i1 @ugt80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok202 = icmp eq i1 %r202, true
  call void @check(i1 %ok202, ptr @name202)
  %r203 = call i1 @ugt80(i80 18446744073709551616, i80 18446744073709551617)
  %ok203 = icmp eq i1 %r203, false
  call void @check(i1 %ok203, ptr @name203)
  %r204 = call i1 @ugt80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok204 = icmp eq i1 %r204, false
  call void @check(i1 %ok204, ptr @name204)
  %r205 = call i1 @uge80(i80 1208925819614629174706175, i80 0)
  %ok205 = icmp eq i1 %r205, true
  call void @check(i1 %ok205, ptr @name205)
  %r206 = call i1 @uge80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok206 = icmp eq i1 %r206, true
  call void @check(i1 %ok206, ptr @name206)
  %r207 = call i1 @uge80(i80 18446744073709551616, i80 18446744073709551617)
  %ok207 = icmp eq i1 %r207, false
  call void @check(i1 %ok207, ptr @name207)
  %r208 = call i1 @uge80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok208 = icmp eq i1 %r208, true
  call void @check(i1 %ok208, ptr @name208)
  %r209 = call i1 @eq80(i80 1208925819614629174706175, i80 0)
  %ok209 = icmp eq i1 %r209, false
  call void @check(i1 %ok209, ptr @name209)
  %r210 = call i1 @eq80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok210 = icmp eq i1 %r210, false
  call void @check(i1 %ok210, ptr @name210)
  %r211 = call i1 @eq80(i80 18446744073709551616, i80 18446744073709551617)
  %ok211 = icmp eq i1 %r211, false
  call void @check(i1 %ok211, ptr @name211)
  %r212 = call i1 @eq80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok212 = icmp eq i1 %r212, true
  call void @check(i1 %ok212, ptr @name212)
  %r213 = call i1 @ne80(i80 1208925819614629174706175, i80 0)
  %ok213 = icmp eq i1 %r213, true
  call void @check(i1 %ok213, ptr @name213)
  %r214 = call i1 @ne80(i80 604462909807314587353088, i80 604462909807314587353087)
  %ok214 = icmp eq i1 %r214, true
  call void @check(i1 %ok214, ptr @name214)
  %r215 = call i1 @ne80(i80 18446744073709551616, i80 18446744073709551617)
  %ok215 = icmp eq i1 %r215, true
  call void @check(i1 %ok215, ptr @name215)
  %r216 = call i1 @ne80(i80 1208925819614629174706175, i80 1208925819614629174706175)
  %ok216 = icmp eq i1 %r216, false
  call void @check(i1 %ok216, ptr @name216)
  %r217 = call i128 @zext80(i80 0)
  %ok217 = icmp eq i128 %r217, 0
  call void @check(i1 %ok217, ptr @name217)
  %r218 = call i128 @zext80(i80 1208925819614629174706175)
  %ok218 = icmp eq i128 %r218, 1208925819614629174706175
  call void @check(i1 %ok218, ptr @name218)
  %r219 = call i128 @zext80(i80 604462909807314587353088)
  %ok219 = icmp eq i128 %r219, 604462909807314587353088
  call void @check(i1 %ok219, ptr @name219)
  %r220 = call i128 @zext80(i80 18446744073709551623)
  %ok220 = icmp eq i128 %r220, 18446744073709551623
  call void @check(i1 %ok220, ptr @name220)
  %r221 = call i128 @sext80(i80 0)
  %ok221 = icmp eq i128 %r221, 0
  call void @check(i1 %ok221, ptr @name221)
  %r222 = call i128 @sext80(i80 1208925819614629174706175)
  %ok222 = icmp eq i128 %r222, -1
  call void @check(i1 %ok222, ptr @name222)
  %r223 = call i128 @sext80(i80 604462909807314587353088)
  %ok223 = icmp eq i128 %r223, -604462909807314587353088
  call void @check(i1 %ok223, ptr @name223)
  %r224 = call i128 @sext80(i80 18446744073709551623)
  %ok224 = icmp eq i128 %r224, 18446744073709551623
  call void @check(i1 %ok224, ptr @name224)
  %r225 = call i80 @trunc80(i128 -18446744073709551615)
  %ok225 = icmp eq i80 %r225, 1208907372870555465154561
  call void @check(i1 %ok225, ptr @name225)
  %r226 = call i80 @stack80(i64 1, i64 2, i64 3, i64 4, i64 5, i80 1208925819614629174706172, i64 17)
  %ok226 = icmp eq i80 %r226, 13
  call void @check(i1 %ok226, ptr @name226)
  %r227 = call i80 @relay80(i80 1208925819614629174706172, i64 17)
  %ok227 = icmp eq i80 %r227, 13
  call void @check(i1 %ok227, ptr @name227)
  %r228 = call i96 @add96(i96 0, i96 0)
  %ok228 = icmp eq i96 %r228, 0
  call void @check(i1 %ok228, ptr @name228)
  %r229 = call i96 @add96(i96 79228162514264337593543950335, i96 1)
  %ok229 = icmp eq i96 %r229, 0
  call void @check(i1 %ok229, ptr @name229)
  %r230 = call i96 @add96(i96 39614081257132168796771975167, i96 17)
  %ok230 = icmp eq i96 %r230, 39614081257132168796771975184
  call void @check(i1 %ok230, ptr @name230)
  %r231 = call i96 @add96(i96 39614081257132168796771975168, i96 79228162514264337593543950335)
  %ok231 = icmp eq i96 %r231, 39614081257132168796771975167
  call void @check(i1 %ok231, ptr @name231)
  %r232 = call i96 @add96(i96 18364758544493064720, i96 81985529216486895)
  %ok232 = icmp eq i96 %r232, 18446744073709551615
  call void @check(i1 %ok232, ptr @name232)
  %r233 = call i96 @add96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok233 = icmp eq i96 %r233, 79228162514264337593543950334
  call void @check(i1 %ok233, ptr @name233)
  %r234 = call i96 @sub96(i96 0, i96 0)
  %ok234 = icmp eq i96 %r234, 0
  call void @check(i1 %ok234, ptr @name234)
  %r235 = call i96 @sub96(i96 79228162514264337593543950335, i96 1)
  %ok235 = icmp eq i96 %r235, 79228162514264337593543950334
  call void @check(i1 %ok235, ptr @name235)
  %r236 = call i96 @sub96(i96 39614081257132168796771975167, i96 17)
  %ok236 = icmp eq i96 %r236, 39614081257132168796771975150
  call void @check(i1 %ok236, ptr @name236)
  %r237 = call i96 @sub96(i96 39614081257132168796771975168, i96 79228162514264337593543950335)
  %ok237 = icmp eq i96 %r237, 39614081257132168796771975169
  call void @check(i1 %ok237, ptr @name237)
  %r238 = call i96 @sub96(i96 18364758544493064720, i96 81985529216486895)
  %ok238 = icmp eq i96 %r238, 18282773015276577825
  call void @check(i1 %ok238, ptr @name238)
  %r239 = call i96 @sub96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok239 = icmp eq i96 %r239, 0
  call void @check(i1 %ok239, ptr @name239)
  %r240 = call i96 @mul96(i96 0, i96 0)
  %ok240 = icmp eq i96 %r240, 0
  call void @check(i1 %ok240, ptr @name240)
  %r241 = call i96 @mul96(i96 79228162514264337593543950335, i96 1)
  %ok241 = icmp eq i96 %r241, 79228162514264337593543950335
  call void @check(i1 %ok241, ptr @name241)
  %r242 = call i96 @mul96(i96 39614081257132168796771975167, i96 17)
  %ok242 = icmp eq i96 %r242, 39614081257132168796771975151
  call void @check(i1 %ok242, ptr @name242)
  %r243 = call i96 @mul96(i96 39614081257132168796771975168, i96 79228162514264337593543950335)
  %ok243 = icmp eq i96 %r243, 39614081257132168796771975168
  call void @check(i1 %ok243, ptr @name243)
  %r244 = call i96 @mul96(i96 18364758544493064720, i96 81985529216486895)
  %ok244 = icmp eq i96 %r244, 53685785400371159558300732656
  call void @check(i1 %ok244, ptr @name244)
  %r245 = call i96 @mul96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok245 = icmp eq i96 %r245, 1
  call void @check(i1 %ok245, ptr @name245)
  %r246 = call i96 @shl96(i96 79228162514264337593543950335, i96 0)
  %ok246 = icmp eq i96 %r246, 79228162514264337593543950335
  call void @check(i1 %ok246, ptr @name246)
  %r247 = call i96 @shl96(i96 79228162514264337593543950335, i96 1)
  %ok247 = icmp eq i96 %r247, 79228162514264337593543950334
  call void @check(i1 %ok247, ptr @name247)
  %r248 = call i96 @shl96(i96 79228162514264337593543950335, i96 63)
  %ok248 = icmp eq i96 %r248, 79228162505040965556689174528
  call void @check(i1 %ok248, ptr @name248)
  %r249 = call i96 @shl96(i96 79228162514264337593543950335, i96 64)
  %ok249 = icmp eq i96 %r249, 79228162495817593519834398720
  call void @check(i1 %ok249, ptr @name249)
  %r250 = call i96 @shl96(i96 79228162514264337593543950335, i96 95)
  %ok250 = icmp eq i96 %r250, 39614081257132168796771975168
  call void @check(i1 %ok250, ptr @name250)
  %r251 = call i96 @shl96(i96 39614081257132168796771975168, i96 0)
  %ok251 = icmp eq i96 %r251, 39614081257132168796771975168
  call void @check(i1 %ok251, ptr @name251)
  %r252 = call i96 @shl96(i96 39614081257132168796771975168, i96 1)
  %ok252 = icmp eq i96 %r252, 0
  call void @check(i1 %ok252, ptr @name252)
  %r253 = call i96 @shl96(i96 39614081257132168796771975168, i96 63)
  %ok253 = icmp eq i96 %r253, 0
  call void @check(i1 %ok253, ptr @name253)
  %r254 = call i96 @shl96(i96 39614081257132168796771975168, i96 64)
  %ok254 = icmp eq i96 %r254, 0
  call void @check(i1 %ok254, ptr @name254)
  %r255 = call i96 @shl96(i96 39614081257132168796771975168, i96 95)
  %ok255 = icmp eq i96 %r255, 0
  call void @check(i1 %ok255, ptr @name255)
  %r256 = call i96 @shl96(i96 81985529216486895, i96 0)
  %ok256 = icmp eq i96 %r256, 81985529216486895
  call void @check(i1 %ok256, ptr @name256)
  %r257 = call i96 @shl96(i96 81985529216486895, i96 1)
  %ok257 = icmp eq i96 %r257, 163971058432973790
  call void @check(i1 %ok257, ptr @name257)
  %r258 = call i96 @shl96(i96 81985529216486895, i96 63)
  %ok258 = icmp eq i96 %r258, 60917653834421767745782677504
  call void @check(i1 %ok258, ptr @name258)
  %r259 = call i96 @shl96(i96 81985529216486895, i96 64)
  %ok259 = icmp eq i96 %r259, 42607145154579197898021404672
  call void @check(i1 %ok259, ptr @name259)
  %r260 = call i96 @shl96(i96 81985529216486895, i96 95)
  %ok260 = icmp eq i96 %r260, 39614081257132168796771975168
  call void @check(i1 %ok260, ptr @name260)
  %r261 = call i96 @lshr96(i96 79228162514264337593543950335, i96 0)
  %ok261 = icmp eq i96 %r261, 79228162514264337593543950335
  call void @check(i1 %ok261, ptr @name261)
  %r262 = call i96 @lshr96(i96 79228162514264337593543950335, i96 1)
  %ok262 = icmp eq i96 %r262, 39614081257132168796771975167
  call void @check(i1 %ok262, ptr @name262)
  %r263 = call i96 @lshr96(i96 79228162514264337593543950335, i96 63)
  %ok263 = icmp eq i96 %r263, 8589934591
  call void @check(i1 %ok263, ptr @name263)
  %r264 = call i96 @lshr96(i96 79228162514264337593543950335, i96 64)
  %ok264 = icmp eq i96 %r264, 4294967295
  call void @check(i1 %ok264, ptr @name264)
  %r265 = call i96 @lshr96(i96 79228162514264337593543950335, i96 95)
  %ok265 = icmp eq i96 %r265, 1
  call void @check(i1 %ok265, ptr @name265)
  %r266 = call i96 @lshr96(i96 39614081257132168796771975168, i96 0)
  %ok266 = icmp eq i96 %r266, 39614081257132168796771975168
  call void @check(i1 %ok266, ptr @name266)
  %r267 = call i96 @lshr96(i96 39614081257132168796771975168, i96 1)
  %ok267 = icmp eq i96 %r267, 19807040628566084398385987584
  call void @check(i1 %ok267, ptr @name267)
  %r268 = call i96 @lshr96(i96 39614081257132168796771975168, i96 63)
  %ok268 = icmp eq i96 %r268, 4294967296
  call void @check(i1 %ok268, ptr @name268)
  %r269 = call i96 @lshr96(i96 39614081257132168796771975168, i96 64)
  %ok269 = icmp eq i96 %r269, 2147483648
  call void @check(i1 %ok269, ptr @name269)
  %r270 = call i96 @lshr96(i96 39614081257132168796771975168, i96 95)
  %ok270 = icmp eq i96 %r270, 1
  call void @check(i1 %ok270, ptr @name270)
  %r271 = call i96 @lshr96(i96 81985529216486895, i96 0)
  %ok271 = icmp eq i96 %r271, 81985529216486895
  call void @check(i1 %ok271, ptr @name271)
  %r272 = call i96 @lshr96(i96 81985529216486895, i96 1)
  %ok272 = icmp eq i96 %r272, 40992764608243447
  call void @check(i1 %ok272, ptr @name272)
  %r273 = call i96 @lshr96(i96 81985529216486895, i96 63)
  %ok273 = icmp eq i96 %r273, 0
  call void @check(i1 %ok273, ptr @name273)
  %r274 = call i96 @lshr96(i96 81985529216486895, i96 64)
  %ok274 = icmp eq i96 %r274, 0
  call void @check(i1 %ok274, ptr @name274)
  %r275 = call i96 @lshr96(i96 81985529216486895, i96 95)
  %ok275 = icmp eq i96 %r275, 0
  call void @check(i1 %ok275, ptr @name275)
  %r276 = call i96 @ashr96(i96 79228162514264337593543950335, i96 0)
  %ok276 = icmp eq i96 %r276, 79228162514264337593543950335
  call void @check(i1 %ok276, ptr @name276)
  %r277 = call i96 @ashr96(i96 79228162514264337593543950335, i96 1)
  %ok277 = icmp eq i96 %r277, 79228162514264337593543950335
  call void @check(i1 %ok277, ptr @name277)
  %r278 = call i96 @ashr96(i96 79228162514264337593543950335, i96 63)
  %ok278 = icmp eq i96 %r278, 79228162514264337593543950335
  call void @check(i1 %ok278, ptr @name278)
  %r279 = call i96 @ashr96(i96 79228162514264337593543950335, i96 64)
  %ok279 = icmp eq i96 %r279, 79228162514264337593543950335
  call void @check(i1 %ok279, ptr @name279)
  %r280 = call i96 @ashr96(i96 79228162514264337593543950335, i96 95)
  %ok280 = icmp eq i96 %r280, 79228162514264337593543950335
  call void @check(i1 %ok280, ptr @name280)
  %r281 = call i96 @ashr96(i96 39614081257132168796771975168, i96 0)
  %ok281 = icmp eq i96 %r281, 39614081257132168796771975168
  call void @check(i1 %ok281, ptr @name281)
  %r282 = call i96 @ashr96(i96 39614081257132168796771975168, i96 1)
  %ok282 = icmp eq i96 %r282, 59421121885698253195157962752
  call void @check(i1 %ok282, ptr @name282)
  %r283 = call i96 @ashr96(i96 39614081257132168796771975168, i96 63)
  %ok283 = icmp eq i96 %r283, 79228162514264337589248983040
  call void @check(i1 %ok283, ptr @name283)
  %r284 = call i96 @ashr96(i96 39614081257132168796771975168, i96 64)
  %ok284 = icmp eq i96 %r284, 79228162514264337591396466688
  call void @check(i1 %ok284, ptr @name284)
  %r285 = call i96 @ashr96(i96 39614081257132168796771975168, i96 95)
  %ok285 = icmp eq i96 %r285, 79228162514264337593543950335
  call void @check(i1 %ok285, ptr @name285)
  %r286 = call i96 @ashr96(i96 81985529216486895, i96 0)
  %ok286 = icmp eq i96 %r286, 81985529216486895
  call void @check(i1 %ok286, ptr @name286)
  %r287 = call i96 @ashr96(i96 81985529216486895, i96 1)
  %ok287 = icmp eq i96 %r287, 40992764608243447
  call void @check(i1 %ok287, ptr @name287)
  %r288 = call i96 @ashr96(i96 81985529216486895, i96 63)
  %ok288 = icmp eq i96 %r288, 0
  call void @check(i1 %ok288, ptr @name288)
  %r289 = call i96 @ashr96(i96 81985529216486895, i96 64)
  %ok289 = icmp eq i96 %r289, 0
  call void @check(i1 %ok289, ptr @name289)
  %r290 = call i96 @ashr96(i96 81985529216486895, i96 95)
  %ok290 = icmp eq i96 %r290, 0
  call void @check(i1 %ok290, ptr @name290)
  %r291 = call i1 @slt96(i96 79228162514264337593543950335, i96 0)
  %ok291 = icmp eq i1 %r291, true
  call void @check(i1 %ok291, ptr @name291)
  %r292 = call i1 @slt96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok292 = icmp eq i1 %r292, true
  call void @check(i1 %ok292, ptr @name292)
  %r293 = call i1 @slt96(i96 18446744073709551616, i96 18446744073709551617)
  %ok293 = icmp eq i1 %r293, true
  call void @check(i1 %ok293, ptr @name293)
  %r294 = call i1 @slt96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok294 = icmp eq i1 %r294, false
  call void @check(i1 %ok294, ptr @name294)
  %r295 = call i1 @sle96(i96 79228162514264337593543950335, i96 0)
  %ok295 = icmp eq i1 %r295, true
  call void @check(i1 %ok295, ptr @name295)
  %r296 = call i1 @sle96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok296 = icmp eq i1 %r296, true
  call void @check(i1 %ok296, ptr @name296)
  %r297 = call i1 @sle96(i96 18446744073709551616, i96 18446744073709551617)
  %ok297 = icmp eq i1 %r297, true
  call void @check(i1 %ok297, ptr @name297)
  %r298 = call i1 @sle96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok298 = icmp eq i1 %r298, true
  call void @check(i1 %ok298, ptr @name298)
  %r299 = call i1 @sgt96(i96 79228162514264337593543950335, i96 0)
  %ok299 = icmp eq i1 %r299, false
  call void @check(i1 %ok299, ptr @name299)
  %r300 = call i1 @sgt96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok300 = icmp eq i1 %r300, false
  call void @check(i1 %ok300, ptr @name300)
  %r301 = call i1 @sgt96(i96 18446744073709551616, i96 18446744073709551617)
  %ok301 = icmp eq i1 %r301, false
  call void @check(i1 %ok301, ptr @name301)
  %r302 = call i1 @sgt96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok302 = icmp eq i1 %r302, false
  call void @check(i1 %ok302, ptr @name302)
  %r303 = call i1 @sge96(i96 79228162514264337593543950335, i96 0)
  %ok303 = icmp eq i1 %r303, false
  call void @check(i1 %ok303, ptr @name303)
  %r304 = call i1 @sge96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok304 = icmp eq i1 %r304, false
  call void @check(i1 %ok304, ptr @name304)
  %r305 = call i1 @sge96(i96 18446744073709551616, i96 18446744073709551617)
  %ok305 = icmp eq i1 %r305, false
  call void @check(i1 %ok305, ptr @name305)
  %r306 = call i1 @sge96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok306 = icmp eq i1 %r306, true
  call void @check(i1 %ok306, ptr @name306)
  %r307 = call i1 @ult96(i96 79228162514264337593543950335, i96 0)
  %ok307 = icmp eq i1 %r307, false
  call void @check(i1 %ok307, ptr @name307)
  %r308 = call i1 @ult96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok308 = icmp eq i1 %r308, false
  call void @check(i1 %ok308, ptr @name308)
  %r309 = call i1 @ult96(i96 18446744073709551616, i96 18446744073709551617)
  %ok309 = icmp eq i1 %r309, true
  call void @check(i1 %ok309, ptr @name309)
  %r310 = call i1 @ult96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok310 = icmp eq i1 %r310, false
  call void @check(i1 %ok310, ptr @name310)
  %r311 = call i1 @ule96(i96 79228162514264337593543950335, i96 0)
  %ok311 = icmp eq i1 %r311, false
  call void @check(i1 %ok311, ptr @name311)
  %r312 = call i1 @ule96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok312 = icmp eq i1 %r312, false
  call void @check(i1 %ok312, ptr @name312)
  %r313 = call i1 @ule96(i96 18446744073709551616, i96 18446744073709551617)
  %ok313 = icmp eq i1 %r313, true
  call void @check(i1 %ok313, ptr @name313)
  %r314 = call i1 @ule96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok314 = icmp eq i1 %r314, true
  call void @check(i1 %ok314, ptr @name314)
  %r315 = call i1 @ugt96(i96 79228162514264337593543950335, i96 0)
  %ok315 = icmp eq i1 %r315, true
  call void @check(i1 %ok315, ptr @name315)
  %r316 = call i1 @ugt96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok316 = icmp eq i1 %r316, true
  call void @check(i1 %ok316, ptr @name316)
  %r317 = call i1 @ugt96(i96 18446744073709551616, i96 18446744073709551617)
  %ok317 = icmp eq i1 %r317, false
  call void @check(i1 %ok317, ptr @name317)
  %r318 = call i1 @ugt96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok318 = icmp eq i1 %r318, false
  call void @check(i1 %ok318, ptr @name318)
  %r319 = call i1 @uge96(i96 79228162514264337593543950335, i96 0)
  %ok319 = icmp eq i1 %r319, true
  call void @check(i1 %ok319, ptr @name319)
  %r320 = call i1 @uge96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok320 = icmp eq i1 %r320, true
  call void @check(i1 %ok320, ptr @name320)
  %r321 = call i1 @uge96(i96 18446744073709551616, i96 18446744073709551617)
  %ok321 = icmp eq i1 %r321, false
  call void @check(i1 %ok321, ptr @name321)
  %r322 = call i1 @uge96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok322 = icmp eq i1 %r322, true
  call void @check(i1 %ok322, ptr @name322)
  %r323 = call i1 @eq96(i96 79228162514264337593543950335, i96 0)
  %ok323 = icmp eq i1 %r323, false
  call void @check(i1 %ok323, ptr @name323)
  %r324 = call i1 @eq96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok324 = icmp eq i1 %r324, false
  call void @check(i1 %ok324, ptr @name324)
  %r325 = call i1 @eq96(i96 18446744073709551616, i96 18446744073709551617)
  %ok325 = icmp eq i1 %r325, false
  call void @check(i1 %ok325, ptr @name325)
  %r326 = call i1 @eq96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok326 = icmp eq i1 %r326, true
  call void @check(i1 %ok326, ptr @name326)
  %r327 = call i1 @ne96(i96 79228162514264337593543950335, i96 0)
  %ok327 = icmp eq i1 %r327, true
  call void @check(i1 %ok327, ptr @name327)
  %r328 = call i1 @ne96(i96 39614081257132168796771975168, i96 39614081257132168796771975167)
  %ok328 = icmp eq i1 %r328, true
  call void @check(i1 %ok328, ptr @name328)
  %r329 = call i1 @ne96(i96 18446744073709551616, i96 18446744073709551617)
  %ok329 = icmp eq i1 %r329, true
  call void @check(i1 %ok329, ptr @name329)
  %r330 = call i1 @ne96(i96 79228162514264337593543950335, i96 79228162514264337593543950335)
  %ok330 = icmp eq i1 %r330, false
  call void @check(i1 %ok330, ptr @name330)
  %r331 = call i128 @zext96(i96 0)
  %ok331 = icmp eq i128 %r331, 0
  call void @check(i1 %ok331, ptr @name331)
  %r332 = call i128 @zext96(i96 79228162514264337593543950335)
  %ok332 = icmp eq i128 %r332, 79228162514264337593543950335
  call void @check(i1 %ok332, ptr @name332)
  %r333 = call i128 @zext96(i96 39614081257132168796771975168)
  %ok333 = icmp eq i128 %r333, 39614081257132168796771975168
  call void @check(i1 %ok333, ptr @name333)
  %r334 = call i128 @zext96(i96 18446744073709551623)
  %ok334 = icmp eq i128 %r334, 18446744073709551623
  call void @check(i1 %ok334, ptr @name334)
  %r335 = call i128 @sext96(i96 0)
  %ok335 = icmp eq i128 %r335, 0
  call void @check(i1 %ok335, ptr @name335)
  %r336 = call i128 @sext96(i96 79228162514264337593543950335)
  %ok336 = icmp eq i128 %r336, -1
  call void @check(i1 %ok336, ptr @name336)
  %r337 = call i128 @sext96(i96 39614081257132168796771975168)
  %ok337 = icmp eq i128 %r337, -39614081257132168796771975168
  call void @check(i1 %ok337, ptr @name337)
  %r338 = call i128 @sext96(i96 18446744073709551623)
  %ok338 = icmp eq i128 %r338, 18446744073709551623
  call void @check(i1 %ok338, ptr @name338)
  %r339 = call i96 @trunc96(i128 -18446744073709551615)
  %ok339 = icmp eq i96 %r339, 79228162495817593519834398721
  call void @check(i1 %ok339, ptr @name339)
  %r340 = call i96 @stack96(i64 1, i64 2, i64 3, i64 4, i64 5, i96 79228162514264337593543950332, i64 17)
  %ok340 = icmp eq i96 %r340, 13
  call void @check(i1 %ok340, ptr @name340)
  %r341 = call i96 @relay96(i96 79228162514264337593543950332, i64 17)
  %ok341 = icmp eq i96 %r341, 13
  call void @check(i1 %ok341, ptr @name341)
  %r342 = call i127 @add127(i127 0, i127 0)
  %ok342 = icmp eq i127 %r342, 0
  call void @check(i1 %ok342, ptr @name342)
  %r343 = call i127 @add127(i127 170141183460469231731687303715884105727, i127 1)
  %ok343 = icmp eq i127 %r343, 0
  call void @check(i1 %ok343, ptr @name343)
  %r344 = call i127 @add127(i127 85070591730234615865843651857942052863, i127 17)
  %ok344 = icmp eq i127 %r344, 85070591730234615865843651857942052880
  call void @check(i1 %ok344, ptr @name344)
  %r345 = call i127 @add127(i127 85070591730234615865843651857942052864, i127 170141183460469231731687303715884105727)
  %ok345 = icmp eq i127 %r345, 85070591730234615865843651857942052863
  call void @check(i1 %ok345, ptr @name345)
  %r346 = call i127 @add127(i127 18364758544493064720, i127 81985529216486895)
  %ok346 = icmp eq i127 %r346, 18446744073709551615
  call void @check(i1 %ok346, ptr @name346)
  %r347 = call i127 @add127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok347 = icmp eq i127 %r347, 170141183460469231731687303715884105726
  call void @check(i1 %ok347, ptr @name347)
  %r348 = call i127 @sub127(i127 0, i127 0)
  %ok348 = icmp eq i127 %r348, 0
  call void @check(i1 %ok348, ptr @name348)
  %r349 = call i127 @sub127(i127 170141183460469231731687303715884105727, i127 1)
  %ok349 = icmp eq i127 %r349, 170141183460469231731687303715884105726
  call void @check(i1 %ok349, ptr @name349)
  %r350 = call i127 @sub127(i127 85070591730234615865843651857942052863, i127 17)
  %ok350 = icmp eq i127 %r350, 85070591730234615865843651857942052846
  call void @check(i1 %ok350, ptr @name350)
  %r351 = call i127 @sub127(i127 85070591730234615865843651857942052864, i127 170141183460469231731687303715884105727)
  %ok351 = icmp eq i127 %r351, 85070591730234615865843651857942052865
  call void @check(i1 %ok351, ptr @name351)
  %r352 = call i127 @sub127(i127 18364758544493064720, i127 81985529216486895)
  %ok352 = icmp eq i127 %r352, 18282773015276577825
  call void @check(i1 %ok352, ptr @name352)
  %r353 = call i127 @sub127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok353 = icmp eq i127 %r353, 0
  call void @check(i1 %ok353, ptr @name353)
  %r354 = call i127 @mul127(i127 0, i127 0)
  %ok354 = icmp eq i127 %r354, 0
  call void @check(i1 %ok354, ptr @name354)
  %r355 = call i127 @mul127(i127 170141183460469231731687303715884105727, i127 1)
  %ok355 = icmp eq i127 %r355, 170141183460469231731687303715884105727
  call void @check(i1 %ok355, ptr @name355)
  %r356 = call i127 @mul127(i127 85070591730234615865843651857942052863, i127 17)
  %ok356 = icmp eq i127 %r356, 85070591730234615865843651857942052847
  call void @check(i1 %ok356, ptr @name356)
  %r357 = call i127 @mul127(i127 85070591730234615865843651857942052864, i127 170141183460469231731687303715884105727)
  %ok357 = icmp eq i127 %r357, 85070591730234615865843651857942052864
  call void @check(i1 %ok357, ptr @name357)
  %r358 = call i127 @mul127(i127 18364758544493064720, i127 81985529216486895)
  %ok358 = icmp eq i127 %r358, 1505644448203263502622459810266844400
  call void @check(i1 %ok358, ptr @name358)
  %r359 = call i127 @mul127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok359 = icmp eq i127 %r359, 1
  call void @check(i1 %ok359, ptr @name359)
  %r360 = call i127 @shl127(i127 170141183460469231731687303715884105727, i127 0)
  %ok360 = icmp eq i127 %r360, 170141183460469231731687303715884105727
  call void @check(i1 %ok360, ptr @name360)
  %r361 = call i127 @shl127(i127 170141183460469231731687303715884105727, i127 1)
  %ok361 = icmp eq i127 %r361, 170141183460469231731687303715884105726
  call void @check(i1 %ok361, ptr @name361)
  %r362 = call i127 @shl127(i127 170141183460469231731687303715884105727, i127 63)
  %ok362 = icmp eq i127 %r362, 170141183460469231722463931679029329920
  call void @check(i1 %ok362, ptr @name362)
  %r363 = call i127 @shl127(i127 170141183460469231731687303715884105727, i127 64)
  %ok363 = icmp eq i127 %r363, 170141183460469231713240559642174554112
  call void @check(i1 %ok363, ptr @name363)
  %r364 = call i127 @shl127(i127 170141183460469231731687303715884105727, i127 126)
  %ok364 = icmp eq i127 %r364, 85070591730234615865843651857942052864
  call void @check(i1 %ok364, ptr @name364)
  %r365 = call i127 @shl127(i127 85070591730234615865843651857942052864, i127 0)
  %ok365 = icmp eq i127 %r365, 85070591730234615865843651857942052864
  call void @check(i1 %ok365, ptr @name365)
  %r366 = call i127 @shl127(i127 85070591730234615865843651857942052864, i127 1)
  %ok366 = icmp eq i127 %r366, 0
  call void @check(i1 %ok366, ptr @name366)
  %r367 = call i127 @shl127(i127 85070591730234615865843651857942052864, i127 63)
  %ok367 = icmp eq i127 %r367, 0
  call void @check(i1 %ok367, ptr @name367)
  %r368 = call i127 @shl127(i127 85070591730234615865843651857942052864, i127 64)
  %ok368 = icmp eq i127 %r368, 0
  call void @check(i1 %ok368, ptr @name368)
  %r369 = call i127 @shl127(i127 85070591730234615865843651857942052864, i127 126)
  %ok369 = icmp eq i127 %r369, 0
  call void @check(i1 %ok369, ptr @name369)
  %r370 = call i127 @shl127(i127 81985529216486895, i127 0)
  %ok370 = icmp eq i127 %r370, 81985529216486895
  call void @check(i1 %ok370, ptr @name370)
  %r371 = call i127 @shl127(i127 81985529216486895, i127 1)
  %ok371 = icmp eq i127 %r371, 163971058432973790
  call void @check(i1 %ok371, ptr @name371)
  %r372 = call i127 @shl127(i127 81985529216486895, i127 63)
  %ok372 = icmp eq i127 %r372, 756183037602085464483798412595036160
  call void @check(i1 %ok372, ptr @name372)
  %r373 = call i127 @shl127(i127 81985529216486895, i127 64)
  %ok373 = icmp eq i127 %r373, 1512366075204170928967596825190072320
  call void @check(i1 %ok373, ptr @name373)
  %r374 = call i127 @shl127(i127 81985529216486895, i127 126)
  %ok374 = icmp eq i127 %r374, 85070591730234615865843651857942052864
  call void @check(i1 %ok374, ptr @name374)
  %r375 = call i127 @lshr127(i127 170141183460469231731687303715884105727, i127 0)
  %ok375 = icmp eq i127 %r375, 170141183460469231731687303715884105727
  call void @check(i1 %ok375, ptr @name375)
  %r376 = call i127 @lshr127(i127 170141183460469231731687303715884105727, i127 1)
  %ok376 = icmp eq i127 %r376, 85070591730234615865843651857942052863
  call void @check(i1 %ok376, ptr @name376)
  %r377 = call i127 @lshr127(i127 170141183460469231731687303715884105727, i127 63)
  %ok377 = icmp eq i127 %r377, 18446744073709551615
  call void @check(i1 %ok377, ptr @name377)
  %r378 = call i127 @lshr127(i127 170141183460469231731687303715884105727, i127 64)
  %ok378 = icmp eq i127 %r378, 9223372036854775807
  call void @check(i1 %ok378, ptr @name378)
  %r379 = call i127 @lshr127(i127 170141183460469231731687303715884105727, i127 126)
  %ok379 = icmp eq i127 %r379, 1
  call void @check(i1 %ok379, ptr @name379)
  %r380 = call i127 @lshr127(i127 85070591730234615865843651857942052864, i127 0)
  %ok380 = icmp eq i127 %r380, 85070591730234615865843651857942052864
  call void @check(i1 %ok380, ptr @name380)
  %r381 = call i127 @lshr127(i127 85070591730234615865843651857942052864, i127 1)
  %ok381 = icmp eq i127 %r381, 42535295865117307932921825928971026432
  call void @check(i1 %ok381, ptr @name381)
  %r382 = call i127 @lshr127(i127 85070591730234615865843651857942052864, i127 63)
  %ok382 = icmp eq i127 %r382, 9223372036854775808
  call void @check(i1 %ok382, ptr @name382)
  %r383 = call i127 @lshr127(i127 85070591730234615865843651857942052864, i127 64)
  %ok383 = icmp eq i127 %r383, 4611686018427387904
  call void @check(i1 %ok383, ptr @name383)
  %r384 = call i127 @lshr127(i127 85070591730234615865843651857942052864, i127 126)
  %ok384 = icmp eq i127 %r384, 1
  call void @check(i1 %ok384, ptr @name384)
  %r385 = call i127 @lshr127(i127 81985529216486895, i127 0)
  %ok385 = icmp eq i127 %r385, 81985529216486895
  call void @check(i1 %ok385, ptr @name385)
  %r386 = call i127 @lshr127(i127 81985529216486895, i127 1)
  %ok386 = icmp eq i127 %r386, 40992764608243447
  call void @check(i1 %ok386, ptr @name386)
  %r387 = call i127 @lshr127(i127 81985529216486895, i127 63)
  %ok387 = icmp eq i127 %r387, 0
  call void @check(i1 %ok387, ptr @name387)
  %r388 = call i127 @lshr127(i127 81985529216486895, i127 64)
  %ok388 = icmp eq i127 %r388, 0
  call void @check(i1 %ok388, ptr @name388)
  %r389 = call i127 @lshr127(i127 81985529216486895, i127 126)
  %ok389 = icmp eq i127 %r389, 0
  call void @check(i1 %ok389, ptr @name389)
  %r390 = call i127 @ashr127(i127 170141183460469231731687303715884105727, i127 0)
  %ok390 = icmp eq i127 %r390, 170141183460469231731687303715884105727
  call void @check(i1 %ok390, ptr @name390)
  %r391 = call i127 @ashr127(i127 170141183460469231731687303715884105727, i127 1)
  %ok391 = icmp eq i127 %r391, 170141183460469231731687303715884105727
  call void @check(i1 %ok391, ptr @name391)
  %r392 = call i127 @ashr127(i127 170141183460469231731687303715884105727, i127 63)
  %ok392 = icmp eq i127 %r392, 170141183460469231731687303715884105727
  call void @check(i1 %ok392, ptr @name392)
  %r393 = call i127 @ashr127(i127 170141183460469231731687303715884105727, i127 64)
  %ok393 = icmp eq i127 %r393, 170141183460469231731687303715884105727
  call void @check(i1 %ok393, ptr @name393)
  %r394 = call i127 @ashr127(i127 170141183460469231731687303715884105727, i127 126)
  %ok394 = icmp eq i127 %r394, 170141183460469231731687303715884105727
  call void @check(i1 %ok394, ptr @name394)
  %r395 = call i127 @ashr127(i127 85070591730234615865843651857942052864, i127 0)
  %ok395 = icmp eq i127 %r395, 85070591730234615865843651857942052864
  call void @check(i1 %ok395, ptr @name395)
  %r396 = call i127 @ashr127(i127 85070591730234615865843651857942052864, i127 1)
  %ok396 = icmp eq i127 %r396, 127605887595351923798765477786913079296
  call void @check(i1 %ok396, ptr @name396)
  %r397 = call i127 @ashr127(i127 85070591730234615865843651857942052864, i127 63)
  %ok397 = icmp eq i127 %r397, 170141183460469231722463931679029329920
  call void @check(i1 %ok397, ptr @name397)
  %r398 = call i127 @ashr127(i127 85070591730234615865843651857942052864, i127 64)
  %ok398 = icmp eq i127 %r398, 170141183460469231727075617697456717824
  call void @check(i1 %ok398, ptr @name398)
  %r399 = call i127 @ashr127(i127 85070591730234615865843651857942052864, i127 126)
  %ok399 = icmp eq i127 %r399, 170141183460469231731687303715884105727
  call void @check(i1 %ok399, ptr @name399)
  %r400 = call i127 @ashr127(i127 81985529216486895, i127 0)
  %ok400 = icmp eq i127 %r400, 81985529216486895
  call void @check(i1 %ok400, ptr @name400)
  %r401 = call i127 @ashr127(i127 81985529216486895, i127 1)
  %ok401 = icmp eq i127 %r401, 40992764608243447
  call void @check(i1 %ok401, ptr @name401)
  %r402 = call i127 @ashr127(i127 81985529216486895, i127 63)
  %ok402 = icmp eq i127 %r402, 0
  call void @check(i1 %ok402, ptr @name402)
  %r403 = call i127 @ashr127(i127 81985529216486895, i127 64)
  %ok403 = icmp eq i127 %r403, 0
  call void @check(i1 %ok403, ptr @name403)
  %r404 = call i127 @ashr127(i127 81985529216486895, i127 126)
  %ok404 = icmp eq i127 %r404, 0
  call void @check(i1 %ok404, ptr @name404)
  %r405 = call i1 @slt127(i127 170141183460469231731687303715884105727, i127 0)
  %ok405 = icmp eq i1 %r405, true
  call void @check(i1 %ok405, ptr @name405)
  %r406 = call i1 @slt127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok406 = icmp eq i1 %r406, true
  call void @check(i1 %ok406, ptr @name406)
  %r407 = call i1 @slt127(i127 18446744073709551616, i127 18446744073709551617)
  %ok407 = icmp eq i1 %r407, true
  call void @check(i1 %ok407, ptr @name407)
  %r408 = call i1 @slt127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok408 = icmp eq i1 %r408, false
  call void @check(i1 %ok408, ptr @name408)
  %r409 = call i1 @sle127(i127 170141183460469231731687303715884105727, i127 0)
  %ok409 = icmp eq i1 %r409, true
  call void @check(i1 %ok409, ptr @name409)
  %r410 = call i1 @sle127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok410 = icmp eq i1 %r410, true
  call void @check(i1 %ok410, ptr @name410)
  %r411 = call i1 @sle127(i127 18446744073709551616, i127 18446744073709551617)
  %ok411 = icmp eq i1 %r411, true
  call void @check(i1 %ok411, ptr @name411)
  %r412 = call i1 @sle127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok412 = icmp eq i1 %r412, true
  call void @check(i1 %ok412, ptr @name412)
  %r413 = call i1 @sgt127(i127 170141183460469231731687303715884105727, i127 0)
  %ok413 = icmp eq i1 %r413, false
  call void @check(i1 %ok413, ptr @name413)
  %r414 = call i1 @sgt127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok414 = icmp eq i1 %r414, false
  call void @check(i1 %ok414, ptr @name414)
  %r415 = call i1 @sgt127(i127 18446744073709551616, i127 18446744073709551617)
  %ok415 = icmp eq i1 %r415, false
  call void @check(i1 %ok415, ptr @name415)
  %r416 = call i1 @sgt127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok416 = icmp eq i1 %r416, false
  call void @check(i1 %ok416, ptr @name416)
  %r417 = call i1 @sge127(i127 170141183460469231731687303715884105727, i127 0)
  %ok417 = icmp eq i1 %r417, false
  call void @check(i1 %ok417, ptr @name417)
  %r418 = call i1 @sge127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok418 = icmp eq i1 %r418, false
  call void @check(i1 %ok418, ptr @name418)
  %r419 = call i1 @sge127(i127 18446744073709551616, i127 18446744073709551617)
  %ok419 = icmp eq i1 %r419, false
  call void @check(i1 %ok419, ptr @name419)
  %r420 = call i1 @sge127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok420 = icmp eq i1 %r420, true
  call void @check(i1 %ok420, ptr @name420)
  %r421 = call i1 @ult127(i127 170141183460469231731687303715884105727, i127 0)
  %ok421 = icmp eq i1 %r421, false
  call void @check(i1 %ok421, ptr @name421)
  %r422 = call i1 @ult127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok422 = icmp eq i1 %r422, false
  call void @check(i1 %ok422, ptr @name422)
  %r423 = call i1 @ult127(i127 18446744073709551616, i127 18446744073709551617)
  %ok423 = icmp eq i1 %r423, true
  call void @check(i1 %ok423, ptr @name423)
  %r424 = call i1 @ult127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok424 = icmp eq i1 %r424, false
  call void @check(i1 %ok424, ptr @name424)
  %r425 = call i1 @ule127(i127 170141183460469231731687303715884105727, i127 0)
  %ok425 = icmp eq i1 %r425, false
  call void @check(i1 %ok425, ptr @name425)
  %r426 = call i1 @ule127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok426 = icmp eq i1 %r426, false
  call void @check(i1 %ok426, ptr @name426)
  %r427 = call i1 @ule127(i127 18446744073709551616, i127 18446744073709551617)
  %ok427 = icmp eq i1 %r427, true
  call void @check(i1 %ok427, ptr @name427)
  %r428 = call i1 @ule127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok428 = icmp eq i1 %r428, true
  call void @check(i1 %ok428, ptr @name428)
  %r429 = call i1 @ugt127(i127 170141183460469231731687303715884105727, i127 0)
  %ok429 = icmp eq i1 %r429, true
  call void @check(i1 %ok429, ptr @name429)
  %r430 = call i1 @ugt127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok430 = icmp eq i1 %r430, true
  call void @check(i1 %ok430, ptr @name430)
  %r431 = call i1 @ugt127(i127 18446744073709551616, i127 18446744073709551617)
  %ok431 = icmp eq i1 %r431, false
  call void @check(i1 %ok431, ptr @name431)
  %r432 = call i1 @ugt127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok432 = icmp eq i1 %r432, false
  call void @check(i1 %ok432, ptr @name432)
  %r433 = call i1 @uge127(i127 170141183460469231731687303715884105727, i127 0)
  %ok433 = icmp eq i1 %r433, true
  call void @check(i1 %ok433, ptr @name433)
  %r434 = call i1 @uge127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok434 = icmp eq i1 %r434, true
  call void @check(i1 %ok434, ptr @name434)
  %r435 = call i1 @uge127(i127 18446744073709551616, i127 18446744073709551617)
  %ok435 = icmp eq i1 %r435, false
  call void @check(i1 %ok435, ptr @name435)
  %r436 = call i1 @uge127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok436 = icmp eq i1 %r436, true
  call void @check(i1 %ok436, ptr @name436)
  %r437 = call i1 @eq127(i127 170141183460469231731687303715884105727, i127 0)
  %ok437 = icmp eq i1 %r437, false
  call void @check(i1 %ok437, ptr @name437)
  %r438 = call i1 @eq127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok438 = icmp eq i1 %r438, false
  call void @check(i1 %ok438, ptr @name438)
  %r439 = call i1 @eq127(i127 18446744073709551616, i127 18446744073709551617)
  %ok439 = icmp eq i1 %r439, false
  call void @check(i1 %ok439, ptr @name439)
  %r440 = call i1 @eq127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok440 = icmp eq i1 %r440, true
  call void @check(i1 %ok440, ptr @name440)
  %r441 = call i1 @ne127(i127 170141183460469231731687303715884105727, i127 0)
  %ok441 = icmp eq i1 %r441, true
  call void @check(i1 %ok441, ptr @name441)
  %r442 = call i1 @ne127(i127 85070591730234615865843651857942052864, i127 85070591730234615865843651857942052863)
  %ok442 = icmp eq i1 %r442, true
  call void @check(i1 %ok442, ptr @name442)
  %r443 = call i1 @ne127(i127 18446744073709551616, i127 18446744073709551617)
  %ok443 = icmp eq i1 %r443, true
  call void @check(i1 %ok443, ptr @name443)
  %r444 = call i1 @ne127(i127 170141183460469231731687303715884105727, i127 170141183460469231731687303715884105727)
  %ok444 = icmp eq i1 %r444, false
  call void @check(i1 %ok444, ptr @name444)
  %r445 = call i128 @zext127(i127 0)
  %ok445 = icmp eq i128 %r445, 0
  call void @check(i1 %ok445, ptr @name445)
  %r446 = call i128 @zext127(i127 170141183460469231731687303715884105727)
  %ok446 = icmp eq i128 %r446, 170141183460469231731687303715884105727
  call void @check(i1 %ok446, ptr @name446)
  %r447 = call i128 @zext127(i127 85070591730234615865843651857942052864)
  %ok447 = icmp eq i128 %r447, 85070591730234615865843651857942052864
  call void @check(i1 %ok447, ptr @name447)
  %r448 = call i128 @zext127(i127 18446744073709551623)
  %ok448 = icmp eq i128 %r448, 18446744073709551623
  call void @check(i1 %ok448, ptr @name448)
  %r449 = call i128 @sext127(i127 0)
  %ok449 = icmp eq i128 %r449, 0
  call void @check(i1 %ok449, ptr @name449)
  %r450 = call i128 @sext127(i127 170141183460469231731687303715884105727)
  %ok450 = icmp eq i128 %r450, -1
  call void @check(i1 %ok450, ptr @name450)
  %r451 = call i128 @sext127(i127 85070591730234615865843651857942052864)
  %ok451 = icmp eq i128 %r451, -85070591730234615865843651857942052864
  call void @check(i1 %ok451, ptr @name451)
  %r452 = call i128 @sext127(i127 18446744073709551623)
  %ok452 = icmp eq i128 %r452, 18446744073709551623
  call void @check(i1 %ok452, ptr @name452)
  %r453 = call i127 @trunc127(i128 -18446744073709551615)
  %ok453 = icmp eq i127 %r453, 170141183460469231713240559642174554113
  call void @check(i1 %ok453, ptr @name453)
  %r454 = call i127 @stack127(i64 1, i64 2, i64 3, i64 4, i64 5, i127 170141183460469231731687303715884105724, i64 17)
  %ok454 = icmp eq i127 %r454, 13
  call void @check(i1 %ok454, ptr @name454)
  %r455 = call i127 @relay127(i127 170141183460469231731687303715884105724, i64 17)
  %ok455 = icmp eq i127 %r455, 13
  call void @check(i1 %ok455, ptr @name455)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
