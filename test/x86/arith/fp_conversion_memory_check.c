#include <stdint.h>
#include <string.h>
extern void convert_sse2_i32_f32(const void *, void *, uint64_t, float);
extern void convert_sse2_i32_f64(const void *, void *, uint64_t, double);
extern void convert_sse2_i64_f32(const void *, void *, uint64_t, float);
extern void convert_sse2_i64_f64(const void *, void *, uint64_t, double);
extern void convert_avx_i32_f32(const void *, void *, uint64_t, float);
extern void convert_avx_i32_f64(const void *, void *, uint64_t, double);
extern void convert_avx_i64_f32(const void *, void *, uint64_t, float);
extern void convert_avx_i64_f64(const void *, void *, uint64_t, double);
extern float convert_before_store(void *, void *, int32_t);
int main(void) {
    int32_t old = -12345;
    if (convert_before_store(&old, &old, 9999) != -12345.0f || old != 9999)
        return 1;
    uint64_t seed = 0x123456789abcdef0ULL;
    {
        unsigned char input[1024 * 4 + 1];
        int32_t values[1024];
        for (unsigned i = 0; i < 1024; ++i) {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            values[i] = i == 0   ? INT32_MIN
                        : i == 1 ? INT32_MAX
                        : i == 2 ? 0
                                 : seed;
            memcpy(input + 1 + i * sizeof(values[i]), values + i,
                   sizeof(values[i]));
        }
        {
            unsigned char output[1024 * 4 + 1];
            convert_sse2_i32_f32(input + 1, output + 1, 0, 0.25);
            convert_sse2_i32_f32(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                float expected = (float)values[i] + (float)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 4 + 1];
            convert_avx_i32_f32(input + 1, output + 1, 0, 0.25);
            convert_avx_i32_f32(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                float expected = (float)values[i] + (float)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 8 + 1];
            convert_sse2_i32_f64(input + 1, output + 1, 0, 0.25);
            convert_sse2_i32_f64(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                double expected = (double)values[i] + (double)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 8 + 1];
            convert_avx_i32_f64(input + 1, output + 1, 0, 0.25);
            convert_avx_i32_f64(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                double expected = (double)values[i] + (double)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
    }
    {
        unsigned char input[1024 * 8 + 1];
        int64_t values[1024];
        for (unsigned i = 0; i < 1024; ++i) {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            values[i] = i == 0   ? INT64_MIN
                        : i == 1 ? INT64_MAX
                        : i == 2 ? 0
                                 : seed;
            memcpy(input + 1 + i * sizeof(values[i]), values + i,
                   sizeof(values[i]));
        }
        {
            unsigned char output[1024 * 4 + 1];
            convert_sse2_i64_f32(input + 1, output + 1, 0, 0.25);
            convert_sse2_i64_f32(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                float expected = (float)values[i] + (float)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 4 + 1];
            convert_avx_i64_f32(input + 1, output + 1, 0, 0.25);
            convert_avx_i64_f32(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                float expected = (float)values[i] + (float)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 8 + 1];
            convert_sse2_i64_f64(input + 1, output + 1, 0, 0.25);
            convert_sse2_i64_f64(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                double expected = (double)values[i] + (double)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
        {
            unsigned char output[1024 * 8 + 1];
            convert_avx_i64_f64(input + 1, output + 1, 0, 0.25);
            convert_avx_i64_f64(input + 1, output + 1, 1024, 0.25);
            for (unsigned i = 0; i < 1024; ++i) {
                double expected = (double)values[i] + (double)0.25, actual;
                memcpy(&actual, output + 1 + i * sizeof(actual),
                       sizeof(actual));
                if (memcmp(&actual, &expected, sizeof(actual)))
                    return 1;
            }
        }
    }
    return 0;
}
