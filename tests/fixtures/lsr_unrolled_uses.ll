@global_data = external global [1000000 x i8]
@array = external global [70000 x float]

define void @unrolled(i64 %n) {
entry:
  br label %head

head:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %i.next = add nuw nsw i64 %i, 1
  %sq = mul i64 %i.next, %i
  %sq32 = trunc i64 %sq to i32
  %half = lshr i32 %sq32, 1
  %i32 = trunc nuw nsw i64 %i to i32
  %k0 = add nuw nsw i32 %half, %i32
  %row = getelementptr inbounds nuw [4 x i8], ptr getelementptr inbounds nuw (i8, ptr @global_data, i64 902416), i64 %i
  %j0 = and i64 %i, -8
  br label %inner

inner:
  %v122 = phi i64 [ %v193, %inner ], [ %j0, %head ]
  %v123 = phi i32 [ %v195, %inner ], [ %k0, %head ]
  %v124 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v122
  %v125 = load float, ptr %v124, align 4
  %v126 = zext nneg i32 %v123 to i64
  %v127 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v126
  %v128 = load float, ptr %v127, align 4
  %v129 = fadd float %v125, %v128
  store float %v129, ptr %v127, align 4
  %v130 = add nuw nsw i64 %v122, 1
  %v131 = trunc nuw nsw i64 %v130 to i32
  %v132 = add nuw nsw i32 %v123, %v131
  %v133 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v130
  %v134 = load float, ptr %v133, align 4
  %v135 = zext nneg i32 %v132 to i64
  %v136 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v135
  %v137 = load float, ptr %v136, align 4
  %v138 = fadd float %v134, %v137
  store float %v138, ptr %v136, align 4
  %v139 = add nuw nsw i64 %v122, 2
  %v140 = trunc nuw nsw i64 %v139 to i32
  %v141 = add nuw nsw i32 %v132, %v140
  %v142 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v139
  %v143 = load float, ptr %v142, align 4
  %v144 = zext nneg i32 %v141 to i64
  %v145 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v144
  %v146 = load float, ptr %v145, align 4
  %v147 = fadd float %v143, %v146
  store float %v147, ptr %v145, align 4
  %v148 = add nuw nsw i64 %v122, 3
  %v149 = trunc nuw nsw i64 %v148 to i32
  %v150 = add nuw nsw i32 %v141, %v149
  %v151 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v148
  %v152 = load float, ptr %v151, align 4
  %v153 = zext nneg i32 %v150 to i64
  %v154 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v153
  %v155 = load float, ptr %v154, align 4
  %v156 = fadd float %v152, %v155
  store float %v156, ptr %v154, align 4
  %v157 = add nuw nsw i64 %v122, 4
  %v158 = trunc nuw nsw i64 %v157 to i32
  %v159 = add nuw nsw i32 %v150, %v158
  %v160 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v157
  %v161 = load float, ptr %v160, align 4
  %v162 = zext nneg i32 %v159 to i64
  %v163 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v162
  %v164 = load float, ptr %v163, align 4
  %v165 = fadd float %v161, %v164
  store float %v165, ptr %v163, align 4
  %v166 = add nuw nsw i64 %v122, 5
  %v167 = trunc nuw nsw i64 %v166 to i32
  %v168 = add nuw nsw i32 %v159, %v167
  %v169 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v166
  %v170 = load float, ptr %v169, align 4
  %v171 = zext nneg i32 %v168 to i64
  %v172 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v171
  %v173 = load float, ptr %v172, align 4
  %v174 = fadd float %v170, %v173
  store float %v174, ptr %v172, align 4
  %v175 = add nuw nsw i64 %v122, 6
  %v176 = trunc nuw nsw i64 %v175 to i32
  %v177 = add nuw nsw i32 %v168, %v176
  %v178 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v175
  %v179 = load float, ptr %v178, align 4
  %v180 = zext nneg i32 %v177 to i64
  %v181 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v180
  %v182 = load float, ptr %v181, align 4
  %v183 = fadd float %v179, %v182
  store float %v183, ptr %v181, align 4
  %v184 = add nuw nsw i64 %v122, 7
  %v185 = trunc nuw nsw i64 %v184 to i32
  %v186 = add nuw nsw i32 %v177, %v185
  %v187 = getelementptr inbounds nuw [1024 x i8], ptr %row, i64 %v184
  %v188 = load float, ptr %v187, align 4
  %v189 = zext nneg i32 %v186 to i64
  %v190 = getelementptr inbounds nuw [4 x i8], ptr @array, i64 %v189
  %v191 = load float, ptr %v190, align 4
  %v192 = fadd float %v188, %v191
  store float %v192, ptr %v190, align 4
  %v193 = add nuw nsw i64 %v122, 8
  %v194 = trunc nuw nsw i64 %v193 to i32
  %v195 = add nuw nsw i32 %v186, %v194
  %v196 = icmp eq i64 %v193, 256
  br i1 %v196, label %latch, label %inner

latch:
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %head

exit:
  ret void
}
