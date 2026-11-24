declare dso_local void @_Z13box_partitioniiiRK3BoxPS_(i32 noundef %0, i32 noundef %1, i32 noundef %2, ptr nofree noundef nonnull readonly align 4 captures(none) dereferenceable(24) %3, ptr noundef %4) local_unnamed_addr
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.umin.i32(i32, i32)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare noundef nonnull ptr @_Znam(i64 noundef) local_unnamed_addr
declare void @abort() local_unnamed_addr
declare noalias noundef ptr @malloc(i64 noundef) local_unnamed_addr
declare noalias noundef ptr @realloc(ptr allocptr noundef captures(none), i64 noundef) local_unnamed_addr

define dso_local void @_Z17box_partition_rcbiiRK3BoxiPPS_PPiS5_S5_S5_(i32 noundef %0, i32 noundef %1, ptr nofree noundef nonnull readonly align 4 captures(none) dereferenceable(24) %2, i32 noundef %3, ptr nofree noundef writeonly captures(none) initializes((0, 8)) %4, ptr nofree noundef writeonly captures(none) %5, ptr nofree noundef writeonly captures(none) %6, ptr nofree noundef writeonly captures(none) %7, ptr nofree noundef writeonly captures(none) %8) local_unnamed_addr {
  %10 = sext i32 %0 to i64
  %11 = tail call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %10, i64 24)
  %12 = extractvalue { i64, i1 } %11, 1
  %13 = extractvalue { i64, i1 } %11, 0
  %14 = select i1 %12, i64 -1, i64 %13
  %15 = tail call noalias noundef nonnull ptr @_Znam(i64 noundef %14)
  store ptr %15, ptr %4, align 8
  tail call void @_Z13box_partitioniiiRK3BoxPS_(i32 noundef 0, i32 noundef %0, i32 noundef 2, ptr noundef nonnull align 4 dereferenceable(24) %2, ptr noundef nonnull %15)
  %16 = sext i32 %1 to i64
  %17 = getelementptr inbounds [24 x i8], ptr %15, i64 %16
  %18 = load i32, ptr %17, align 4
  %19 = getelementptr inbounds nuw i8, ptr %17, i64 8
  %20 = load i32, ptr %19, align 4
  %21 = getelementptr inbounds nuw i8, ptr %17, i64 16
  %22 = load i32, ptr %21, align 4
  %23 = getelementptr inbounds nuw i8, ptr %17, i64 4
  %24 = load i32, ptr %23, align 4
  %25 = sub nsw i32 %24, %18
  %26 = freeze i32 %25
  %27 = getelementptr inbounds nuw i8, ptr %17, i64 12
  %28 = load i32, ptr %27, align 4
  %29 = sub nsw i32 %28, %20
  %30 = freeze i32 %29
  %31 = getelementptr inbounds nuw i8, ptr %17, i64 20
  %32 = load i32, ptr %31, align 4
  %33 = sub nsw i32 %32, %22
  %34 = freeze i32 %33
  %35 = shl nsw i32 %3, 1
  %36 = add nsw i32 %26, %35
  %37 = add nsw i32 %30, %35
  %38 = add nsw i32 %34, %35
  %39 = mul nsw i32 %37, %36
  %40 = mul nsw i32 %39, %38
  %41 = sext i32 %40 to i64
  %42 = shl nsw i64 %41, 2
  %43 = tail call noalias ptr @malloc(i64 noundef %42)
  %44 = add nsw i32 %0, 1
  %45 = sext i32 %44 to i64
  %46 = shl nsw i64 %45, 2
  %47 = tail call noalias ptr @malloc(i64 noundef %46)
  %48 = tail call noalias ptr @malloc(i64 noundef %46)
  %49 = sub nsw i32 %18, %3
  %50 = add nsw i32 %24, %3
  %51 = sub nsw i32 %20, %3
  %52 = add nsw i32 %28, %3
  %53 = sub nsw i32 %22, %3
  %54 = add nsw i32 %32, %3
  %55 = icmp sgt i32 %40, 0
  br i1 %55, label %56, label %59

56:
  %57 = zext nneg i32 %40 to i64
  %58 = shl nuw nsw i64 %57, 2
  tail call void @llvm.memset.p0.i64(ptr align 4 %43, i8 -1, i64 %58, i1 false)
  br label %59

59:
  %60 = icmp sgt i32 %0, 0
  br i1 %60, label %61, label %467

61:
  %62 = sub i32 0, %3
  %63 = add i32 %34, %3
  %64 = icmp sgt i32 %63, %62
  %65 = add i32 %30, %3
  %66 = add i32 %26, %3
  %67 = icmp sgt i32 %66, %62
  br i1 %64, label %70, label %68

68:
  %69 = zext nneg i32 %0 to i64
  br label %464

70:
  %71 = icmp sgt i32 %65, %62
  %72 = zext nneg i32 %0 to i64
  br i1 %71, label %73, label %464

73:
  br i1 %67, label %74, label %89

74:
  %75 = add i32 %26, %35
  %76 = add i32 %75, -1
  %77 = insertelement <32 x i32> poison, i32 %3, i64 0
  %78 = shufflevector <32 x i32> %77, <32 x i32> poison, <32 x i32> zeroinitializer
  %79 = insertelement <32 x i32> poison, i32 %62, i64 0
  %80 = shufflevector <32 x i32> %79, <32 x i32> poison, <32 x i32> zeroinitializer
  %81 = add <32 x i32> %80, <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %82 = add i32 %26, %35
  %83 = add i32 %82, -1
  %84 = insertelement <32 x i32> poison, i32 %3, i64 0
  %85 = shufflevector <32 x i32> %84, <32 x i32> poison, <32 x i32> zeroinitializer
  %86 = insertelement <32 x i32> poison, i32 %62, i64 0
  %87 = shufflevector <32 x i32> %86, <32 x i32> poison, <32 x i32> zeroinitializer
  %88 = add <32 x i32> %87, <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  br label %91

89:
  %90 = shl nuw nsw i64 %72, 2
  tail call void @llvm.memset.p0.i64(ptr align 4 %47, i8 0, i64 %90, i1 false)
  tail call void @llvm.memset.p0.i64(ptr align 4 %48, i8 0, i64 %90, i1 false)
  br label %467

91:
  %92 = phi i64 [ %461, %456 ], [ 0, %74 ]
  %93 = phi i32 [ %460, %456 ], [ 0, %74 ]
  %94 = phi i32 [ %459, %456 ], [ 0, %74 ]
  %95 = phi ptr [ %458, %456 ], [ null, %74 ]
  %96 = phi i32 [ %457, %456 ], [ 0, %74 ]
  %97 = trunc i64 %92 to i32
  %98 = add i32 %1, %97
  %99 = srem i32 %98, %0
  %100 = getelementptr inbounds nuw [4 x i8], ptr %47, i64 %92
  store i32 %93, ptr %100, align 4
  %101 = getelementptr inbounds nuw [4 x i8], ptr %48, i64 %92
  store i32 %94, ptr %101, align 4
  %102 = sext i32 %99 to i64
  %103 = getelementptr inbounds [24 x i8], ptr %15, i64 %102
  %104 = load i32, ptr %103, align 4
  %105 = icmp sgt i32 %50, %104
  br i1 %105, label %106, label %456

106:
  %107 = getelementptr inbounds nuw i8, ptr %103, i64 4
  %108 = load i32, ptr %107, align 4
  %109 = icmp sgt i32 %108, %49
  br i1 %109, label %110, label %456

110:
  %111 = getelementptr inbounds nuw i8, ptr %103, i64 8
  %112 = load i32, ptr %111, align 4
  %113 = icmp sgt i32 %52, %112
  br i1 %113, label %114, label %456

114:
  %115 = getelementptr inbounds nuw i8, ptr %103, i64 12
  %116 = load i32, ptr %115, align 4
  %117 = icmp sgt i32 %116, %51
  br i1 %117, label %118, label %456

118:
  %119 = getelementptr inbounds nuw i8, ptr %103, i64 16
  %120 = load i32, ptr %119, align 4
  %121 = icmp sgt i32 %54, %120
  br i1 %121, label %122, label %456

122:
  %123 = getelementptr inbounds nuw i8, ptr %103, i64 20
  %124 = load i32, ptr %123, align 4
  %125 = icmp sgt i32 %124, %53
  br i1 %125, label %126, label %456

126:
  %127 = icmp ne i32 %1, %99
  %128 = sub nsw i32 %120, %3
  %129 = add nsw i32 %124, %3
  %130 = sub nsw i32 %112, %3
  %131 = add nsw i32 %116, %3
  %132 = sub nsw i32 %104, %3
  %133 = add nsw i32 %108, %3
  br label %134

134:
  %135 = phi i32 [ %453, %449 ], [ %93, %126 ]
  %136 = phi i32 [ %452, %449 ], [ %94, %126 ]
  %137 = phi i32 [ %454, %449 ], [ %62, %126 ]
  %138 = phi ptr [ %451, %449 ], [ %95, %126 ]
  %139 = phi i32 [ %450, %449 ], [ %96, %126 ]
  %140 = add nsw i32 %137, %22
  %141 = add i32 %137, %3
  %142 = icmp sgt i32 %141, -1
  %143 = icmp sle i32 %120, %140
  %144 = icmp slt i32 %140, %124
  %145 = and i1 %143, %144
  %146 = icmp slt i32 %137, %34
  %147 = icmp sle i32 %128, %140
  %148 = icmp slt i32 %140, %129
  br i1 %142, label %149, label %463

149:
  %150 = icmp sgt i32 %137, -1
  %151 = and i1 %127, %150
  %152 = freeze i1 %151
  br i1 %152, label %252, label %153

153:
  %154 = phi i32 [ %249, %248 ], [ %135, %149 ]
  %155 = phi i32 [ %250, %248 ], [ %62, %149 ]
  %156 = add nsw i32 %155, %20
  %157 = add i32 %155, %3
  %158 = icmp sgt i32 %157, -1
  %159 = icmp sle i32 %112, %156
  %160 = icmp slt i32 %156, %116
  %161 = and i1 %159, %160
  %162 = select i1 %145, i1 %161, i1 false
  br i1 %158, label %163, label %463

163:
  %164 = load i32, ptr %23, align 4
  %165 = add i32 %164, %35
  %166 = load i32, ptr %17, align 4
  %167 = sub i32 %165, %166
  %168 = load i32, ptr %27, align 4
  %169 = add nsw i32 %168, %35
  %170 = load i32, ptr %19, align 4
  %171 = sub i32 %169, %170
  %172 = load i32, ptr %31, align 4
  %173 = add nsw i32 %172, %35
  %174 = load i32, ptr %21, align 4
  %175 = sub i32 %173, %174
  %176 = icmp slt i32 %157, %171
  %177 = icmp slt i32 %141, %175
  %178 = select i1 %176, i1 %177, i1 false
  %179 = mul nsw i32 %171, %141
  %180 = add nuw i32 %179, %157
  %181 = mul i32 %180, %167
  %182 = freeze i1 %178
  br i1 %182, label %183, label %463

183:
  %184 = freeze i1 %162
  br i1 %184, label %227, label %185

185:
  %186 = tail call i32 @llvm.smax.i32(i32 %167, i32 0)
  %187 = tail call i32 @llvm.umin.i32(i32 %186, i32 %76)
  %188 = add nuw i32 %187, 1
  %189 = icmp samesign ult i32 %187, 31
  br i1 %189, label %215, label %190

190:
  %191 = and i32 %188, -32
  %192 = sub i32 %191, %3
  %193 = insertelement <32 x i32> poison, i32 %167, i64 0
  %194 = shufflevector <32 x i32> %193, <32 x i32> poison, <32 x i32> zeroinitializer
  %195 = insertelement <32 x i32> poison, i32 %181, i64 0
  %196 = shufflevector <32 x i32> %195, <32 x i32> poison, <32 x i32> zeroinitializer
  %197 = add <32 x i32> %78, %196
  br label %198

198:
  %199 = phi i32 [ 0, %190 ], [ %211, %209 ]
  %200 = phi <32 x i32> [ %81, %190 ], [ %210, %209 ]
  %201 = add nsw <32 x i32> %200, %78
  %202 = icmp sge <32 x i32> %201, %194
  %203 = add <32 x i32> %200, %197
  %204 = icmp slt <32 x i32> %203, zeroinitializer
  %205 = select <32 x i1> %202, <32 x i1> splat (i1 true), <32 x i1> %204
  %206 = freeze <32 x i1> %205
  %207 = bitcast <32 x i1> %206 to i32
  %208 = icmp eq i32 %207, 0
  br i1 %208, label %209, label %463

209:
  %210 = add <32 x i32> %200, splat (i32 32)
  %211 = add nuw i32 %199, 32
  %212 = icmp eq i32 %211, %191
  br i1 %212, label %213, label %198

213:
  %214 = icmp eq i32 %188, %191
  br i1 %214, label %248, label %215

215:
  %216 = phi i32 [ %62, %185 ], [ %192, %213 ]
  br label %217

217:
  %218 = phi i32 [ %225, %224 ], [ %216, %215 ]
  %219 = add nsw i32 %218, %3
  %220 = icmp sge i32 %219, %167
  %221 = add nuw nsw i32 %219, %181
  %222 = icmp slt i32 %221, 0
  %223 = select i1 %220, i1 true, i1 %222
  br i1 %223, label %463, label %224

224:
  %225 = add i32 %218, 1
  %226 = icmp eq i32 %225, %66
  br i1 %226, label %248, label %217

227:
  %228 = phi i32 [ %245, %244 ], [ %154, %183 ]
  %229 = phi i32 [ %246, %244 ], [ %62, %183 ]
  %230 = add nsw i32 %229, %18
  %231 = add nsw i32 %229, %3
  %232 = icmp slt i32 %231, %167
  br i1 %232, label %233, label %463

233:
  %234 = add nuw nsw i32 %231, %181
  %235 = icmp slt i32 %234, 0
  br i1 %235, label %463, label %236

236:
  %237 = icmp sle i32 %104, %230
  %238 = icmp slt i32 %230, %108
  %239 = and i1 %237, %238
  br i1 %239, label %240, label %244

240:
  %241 = add nsw i32 %228, 1
  %242 = zext nneg i32 %234 to i64
  %243 = getelementptr inbounds nuw [4 x i8], ptr %43, i64 %242
  store i32 %228, ptr %243, align 4
  br label %244

244:
  %245 = phi i32 [ %241, %240 ], [ %228, %236 ]
  %246 = add i32 %229, 1
  %247 = icmp eq i32 %246, %66
  br i1 %247, label %248, label %227

248:
  %249 = phi i32 [ %154, %213 ], [ %245, %244 ], [ %154, %224 ]
  %250 = add nsw i32 %155, 1
  %251 = icmp eq i32 %250, %65
  br i1 %251, label %449, label %153

252:
  %253 = phi i32 [ %446, %442 ], [ %135, %149 ]
  %254 = phi i32 [ %445, %442 ], [ %136, %149 ]
  %255 = phi i32 [ %447, %442 ], [ %62, %149 ]
  %256 = phi ptr [ %444, %442 ], [ %138, %149 ]
  %257 = phi i32 [ %443, %442 ], [ %139, %149 ]
  %258 = add nsw i32 %255, %20
  %259 = add i32 %255, %3
  %260 = icmp sgt i32 %259, -1
  %261 = icmp sle i32 %112, %258
  %262 = icmp slt i32 %258, %116
  %263 = and i1 %261, %262
  %264 = select i1 %145, i1 %263, i1 false
  %265 = freeze i1 %264
  %266 = icmp slt i32 %255, %30
  %267 = icmp sle i32 %130, %258
  %268 = icmp slt i32 %258, %131
  br i1 %260, label %269, label %463

269:
  %270 = icmp sgt i32 %255, -1
  %271 = and i1 %146, %270
  %272 = freeze i1 %271
  br i1 %272, label %357, label %273

273:
  %274 = load i32, ptr %23, align 4
  %275 = add i32 %274, %35
  %276 = load i32, ptr %17, align 4
  %277 = sub i32 %275, %276
  %278 = load i32, ptr %27, align 4
  %279 = add nsw i32 %278, %35
  %280 = load i32, ptr %19, align 4
  %281 = sub i32 %279, %280
  %282 = load i32, ptr %31, align 4
  %283 = add nsw i32 %282, %35
  %284 = load i32, ptr %21, align 4
  %285 = sub i32 %283, %284
  %286 = icmp slt i32 %259, %281
  %287 = icmp slt i32 %141, %285
  %288 = select i1 %286, i1 %287, i1 false
  %289 = mul nsw i32 %281, %141
  %290 = add nuw i32 %289, %259
  %291 = mul i32 %290, %277
  %292 = freeze i1 %288
  br i1 %292, label %293, label %463

293:
  br i1 %265, label %336, label %294

294:
  %295 = tail call i32 @llvm.smax.i32(i32 %277, i32 0)
  %296 = tail call i32 @llvm.umin.i32(i32 %295, i32 %83)
  %297 = add nuw i32 %296, 1
  %298 = icmp samesign ult i32 %296, 31
  br i1 %298, label %324, label %299

299:
  %300 = and i32 %297, -32
  %301 = sub i32 %300, %3
  %302 = insertelement <32 x i32> poison, i32 %277, i64 0
  %303 = shufflevector <32 x i32> %302, <32 x i32> poison, <32 x i32> zeroinitializer
  %304 = insertelement <32 x i32> poison, i32 %291, i64 0
  %305 = shufflevector <32 x i32> %304, <32 x i32> poison, <32 x i32> zeroinitializer
  %306 = add <32 x i32> %85, %305
  br label %307

307:
  %308 = phi i32 [ 0, %299 ], [ %320, %318 ]
  %309 = phi <32 x i32> [ %88, %299 ], [ %319, %318 ]
  %310 = add nsw <32 x i32> %309, %85
  %311 = icmp sge <32 x i32> %310, %303
  %312 = add <32 x i32> %309, %306
  %313 = icmp slt <32 x i32> %312, zeroinitializer
  %314 = select <32 x i1> %311, <32 x i1> splat (i1 true), <32 x i1> %313
  %315 = freeze <32 x i1> %314
  %316 = bitcast <32 x i1> %315 to i32
  %317 = icmp eq i32 %316, 0
  br i1 %317, label %318, label %463

318:
  %319 = add <32 x i32> %309, splat (i32 32)
  %320 = add nuw i32 %308, 32
  %321 = icmp eq i32 %320, %300
  br i1 %321, label %322, label %307

322:
  %323 = icmp eq i32 %297, %300
  br i1 %323, label %442, label %324

324:
  %325 = phi i32 [ %62, %294 ], [ %301, %322 ]
  br label %326

326:
  %327 = phi i32 [ %334, %333 ], [ %325, %324 ]
  %328 = add nsw i32 %327, %3
  %329 = icmp sge i32 %328, %277
  %330 = add nuw nsw i32 %328, %291
  %331 = icmp slt i32 %330, 0
  %332 = select i1 %329, i1 true, i1 %331
  br i1 %332, label %463, label %333

333:
  %334 = add i32 %327, 1
  %335 = icmp eq i32 %334, %66
  br i1 %335, label %442, label %326

336:
  %337 = phi i32 [ %354, %353 ], [ %253, %293 ]
  %338 = phi i32 [ %355, %353 ], [ %62, %293 ]
  %339 = add nsw i32 %338, %18
  %340 = add nsw i32 %338, %3
  %341 = icmp slt i32 %340, %277
  br i1 %341, label %342, label %463

342:
  %343 = add nuw nsw i32 %340, %291
  %344 = icmp slt i32 %343, 0
  br i1 %344, label %463, label %345

345:
  %346 = icmp sle i32 %104, %339
  %347 = icmp slt i32 %339, %108
  %348 = and i1 %346, %347
  br i1 %348, label %349, label %353

349:
  %350 = add nsw i32 %337, 1
  %351 = zext nneg i32 %343 to i64
  %352 = getelementptr inbounds nuw [4 x i8], ptr %43, i64 %351
  store i32 %337, ptr %352, align 4
  br label %353

353:
  %354 = phi i32 [ %350, %349 ], [ %337, %345 ]
  %355 = add i32 %338, 1
  %356 = icmp eq i32 %355, %66
  br i1 %356, label %442, label %336

357:
  %358 = phi i32 [ %398, %436 ], [ %253, %269 ]
  %359 = phi i32 [ %439, %436 ], [ %254, %269 ]
  %360 = phi i32 [ %440, %436 ], [ %62, %269 ]
  %361 = phi ptr [ %438, %436 ], [ %256, %269 ]
  %362 = phi i32 [ %437, %436 ], [ %257, %269 ]
  %363 = add nsw i32 %360, %18
  %364 = load i32, ptr %23, align 4
  %365 = add nsw i32 %364, %35
  %366 = load i32, ptr %17, align 4
  %367 = sub i32 %365, %366
  %368 = load i32, ptr %27, align 4
  %369 = add nsw i32 %368, %35
  %370 = load i32, ptr %19, align 4
  %371 = sub i32 %369, %370
  %372 = add nsw i32 %360, %3
  %373 = icmp slt i32 %372, %367
  br i1 %373, label %374, label %463

374:
  %375 = load i32, ptr %31, align 4
  %376 = add nsw i32 %375, %35
  %377 = load i32, ptr %21, align 4
  %378 = sub i32 %376, %377
  %379 = icmp slt i32 %259, %371
  %380 = icmp slt i32 %141, %378
  %381 = select i1 %379, i1 %380, i1 false
  br i1 %381, label %382, label %463

382:
  %383 = mul nsw i32 %371, %141
  %384 = add nuw i32 %383, %259
  %385 = mul i32 %384, %367
  %386 = add nuw nsw i32 %385, %372
  %387 = icmp slt i32 %386, 0
  br i1 %387, label %463, label %388

388:
  %389 = icmp sle i32 %104, %363
  %390 = icmp slt i32 %363, %108
  %391 = and i1 %389, %390
  %392 = select i1 %265, i1 %391, i1 false
  br i1 %392, label %393, label %397

393:
  %394 = add nsw i32 %358, 1
  %395 = zext nneg i32 %386 to i64
  %396 = getelementptr inbounds nuw [4 x i8], ptr %43, i64 %395
  store i32 %358, ptr %396, align 4
  br label %397

397:
  %398 = phi i32 [ %394, %393 ], [ %358, %388 ]
  %399 = icmp sgt i32 %360, -1
  %400 = and i1 %266, %399
  %401 = icmp slt i32 %360, %26
  %402 = and i1 %401, %400
  %403 = select i1 %402, i1 %147, i1 false
  %404 = select i1 %403, i1 %148, i1 false
  %405 = select i1 %404, i1 %267, i1 false
  %406 = select i1 %405, i1 %268, i1 false
  %407 = icmp sle i32 %132, %363
  %408 = select i1 %406, i1 %407, i1 false
  %409 = icmp slt i32 %363, %133
  %410 = select i1 %408, i1 %409, i1 false
  br i1 %410, label %411, label %436

411:
  %412 = phi i32 [ %414, %411 ], [ 32, %397 ]
  %413 = icmp sgt i32 %412, %359
  %414 = shl i32 %412, 1
  br i1 %413, label %415, label %411

415:
  %416 = add nsw i32 %359, 1
  %417 = icmp eq ptr %361, null
  br i1 %417, label %424, label %418

418:
  %419 = icmp slt i32 %362, %412
  br i1 %419, label %420, label %428

420:
  %421 = sext i32 %412 to i64
  %422 = shl nsw i64 %421, 2
  %423 = tail call ptr @realloc(ptr noundef nonnull %361, i64 noundef %422)
  br label %428

424:
  %425 = sext i32 %412 to i64
  %426 = shl nsw i64 %425, 2
  %427 = tail call noalias ptr @malloc(i64 noundef %426)
  br label %428

428:
  %429 = phi i32 [ %362, %418 ], [ %412, %420 ], [ %412, %424 ]
  %430 = phi ptr [ %361, %418 ], [ %423, %420 ], [ %427, %424 ]
  %431 = zext nneg i32 %386 to i64
  %432 = getelementptr inbounds nuw [4 x i8], ptr %43, i64 %431
  %433 = load i32, ptr %432, align 4
  %434 = sext i32 %359 to i64
  %435 = getelementptr inbounds [4 x i8], ptr %430, i64 %434
  store i32 %433, ptr %435, align 4
  br label %436

436:
  %437 = phi i32 [ %429, %428 ], [ %362, %397 ]
  %438 = phi ptr [ %430, %428 ], [ %361, %397 ]
  %439 = phi i32 [ %416, %428 ], [ %359, %397 ]
  %440 = add i32 %360, 1
  %441 = icmp eq i32 %440, %66
  br i1 %441, label %442, label %357

442:
  %443 = phi i32 [ %257, %322 ], [ %257, %353 ], [ %437, %436 ], [ %257, %333 ]
  %444 = phi ptr [ %256, %322 ], [ %256, %353 ], [ %438, %436 ], [ %256, %333 ]
  %445 = phi i32 [ %254, %322 ], [ %254, %353 ], [ %439, %436 ], [ %254, %333 ]
  %446 = phi i32 [ %253, %322 ], [ %354, %353 ], [ %398, %436 ], [ %253, %333 ]
  %447 = add nsw i32 %255, 1
  %448 = icmp eq i32 %447, %65
  br i1 %448, label %449, label %252

449:
  %450 = phi i32 [ %443, %442 ], [ %139, %248 ]
  %451 = phi ptr [ %444, %442 ], [ %138, %248 ]
  %452 = phi i32 [ %445, %442 ], [ %136, %248 ]
  %453 = phi i32 [ %446, %442 ], [ %249, %248 ]
  %454 = add nsw i32 %137, 1
  %455 = icmp eq i32 %454, %63
  br i1 %455, label %456, label %134

456:
  %457 = phi i32 [ %96, %91 ], [ %96, %122 ], [ %96, %118 ], [ %96, %114 ], [ %96, %110 ], [ %96, %106 ], [ %450, %449 ]
  %458 = phi ptr [ %95, %91 ], [ %95, %122 ], [ %95, %118 ], [ %95, %114 ], [ %95, %110 ], [ %95, %106 ], [ %451, %449 ]
  %459 = phi i32 [ %94, %91 ], [ %94, %122 ], [ %94, %118 ], [ %94, %114 ], [ %94, %110 ], [ %94, %106 ], [ %452, %449 ]
  %460 = phi i32 [ %93, %91 ], [ %93, %122 ], [ %93, %118 ], [ %93, %114 ], [ %93, %110 ], [ %93, %106 ], [ %453, %449 ]
  %461 = add nuw nsw i64 %92, 1
  %462 = icmp eq i64 %461, %72
  br i1 %462, label %467, label %91

463:
  tail call void @abort()
  unreachable

464:
  %465 = phi i64 [ %69, %68 ], [ %72, %70 ]
  %466 = shl nuw nsw i64 %465, 2
  tail call void @llvm.memset.p0.i64(ptr align 4 %47, i8 0, i64 %466, i1 false)
  tail call void @llvm.memset.p0.i64(ptr align 4 %48, i8 0, i64 %466, i1 false)
  br label %467

467:
  %468 = phi ptr [ null, %59 ], [ null, %464 ], [ null, %89 ], [ %458, %456 ]
  %469 = phi i32 [ 0, %59 ], [ 0, %464 ], [ 0, %89 ], [ %459, %456 ]
  %470 = phi i32 [ 0, %59 ], [ 0, %464 ], [ 0, %89 ], [ %460, %456 ]
  %471 = getelementptr inbounds [4 x i8], ptr %47, i64 %10
  store i32 %470, ptr %471, align 4
  %472 = getelementptr inbounds [4 x i8], ptr %48, i64 %10
  store i32 %469, ptr %472, align 4
  store ptr %43, ptr %5, align 8
  store ptr %47, ptr %6, align 8
  store ptr %48, ptr %7, align 8
  store ptr %468, ptr %8, align 8
  ret void
}
