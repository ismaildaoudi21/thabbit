/* Run against the shipped Android ARMv7 ORT library, without Flutter or a microphone.
 * Build with the Android NDK and the official v1.23.0 onnxruntime_c_api.h.
 * LD_LIBRARY_PATH=<dir> <dir>/ctc-probe legacy|fixed model.onnx [audio.f32] [seconds]
 * Omitting audio checks session creation only. See ANDROID_SIGBUS_0_1_9.md.
 */
#include "onnxruntime_c_api.h"
#include <dlfcn.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

static const OrtApi* api;
#define CHECK(expr) do { \
  OrtStatus* status = (expr); \
  if (status) { fprintf(stderr, "ORT error: %s\n", api->GetErrorMessage(status)); \
    api->ReleaseStatus(status); exit(1); } \
} while (0)

static double seconds(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec + ts.tv_nsec / 1e9;
}

int main(int argc, char** argv) {
  setbuf(stdout, NULL);
  if (argc < 3 || (strcmp(argv[1], "legacy") && strcmp(argv[1], "fixed"))) {
    fprintf(stderr, "usage: ctc-probe legacy|fixed model.onnx [audio.f32] [1|3|6]\n");
    return 2;
  }
  void* library = dlopen("libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
  if (!library) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 3; }
  const OrtApiBase* (*get_base)(void) = dlsym(library, "OrtGetApiBase");
  if (!get_base) { fprintf(stderr, "OrtGetApiBase missing\n"); return 3; }
  api = get_base()->GetApi(ORT_API_VERSION);
  if (!api) return 3;
  printf("runtime=%s pointer_bits=%zu mode=%s pid=%d\n",
      get_base()->GetVersionString(), sizeof(void*) * 8, argv[1], getpid());
  OrtEnv* env = NULL;
  OrtSessionOptions* options = NULL;
  OrtSession* session = NULL;
  CHECK(api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "thabbit-probe", &env));
  CHECK(api->CreateSessionOptions(&options));
  CHECK(api->SetIntraOpNumThreads(options, 2));
  CHECK(api->SetInterOpNumThreads(options, 1));
  CHECK(api->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL));
  CHECK(api->DisableCpuMemArena(options));
  CHECK(api->DisableMemPattern(options));
  CHECK(api->AddSessionConfigEntry(options, "session.disable_prepacking", "1"));
  if (!strcmp(argv[1], "fixed")) {
    CHECK(api->AddSessionConfigEntry(options, "optimization.disable_specified_optimizers",
                                    "CommonSubexpressionElimination"));
  }
  double started = seconds();
  printf("session-create\n");
  CHECK(api->CreateSession(env, argv[2], options, &session));
  printf("session-ready seconds=%.3f\n", seconds() - started);
  if (argc >= 4) {
    float* samples = calloc(96000, sizeof(float));
    FILE* audio = fopen(argv[3], "rb");
    if (!samples || !audio || fread(samples, sizeof(float), 96000, audio) != 96000) {
      fprintf(stderr, "Expected 96000 float32 audio samples\n"); return 4;
    }
    fclose(audio);
    OrtMemoryInfo* memory = NULL;
    CHECK(api->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &memory));
    const int lengths[] = {16000, 48000, 96000};
    const int only_seconds = argc >= 5 ? atoi(argv[4]) : 0;
    if (only_seconds && only_seconds != 1 && only_seconds != 3 && only_seconds != 6) return 2;
    for (int run = 0; run < 3; ++run) {
      if (only_seconds && lengths[run] != only_seconds * 16000) continue;
      int64_t shape[] = {1, lengths[run]};
      OrtValue* input = NULL;
      OrtValue* output = NULL;
      CHECK(api->CreateTensorWithDataAsOrtValue(memory, samples, lengths[run] * sizeof(float),
          shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input));
      const char* input_names[] = {"input_values"};
      const char* output_names[] = {"logprobs"};
      started = seconds();
      printf("inference-start samples=%d\n", lengths[run]);
      CHECK(api->Run(session, NULL, input_names, (const OrtValue* const*)&input, 1,
                     output_names, 1, &output));
      OrtTensorTypeAndShapeInfo* info = NULL;
      CHECK(api->GetTensorTypeAndShape(output, &info));
      int64_t dims[3];
      size_t rank;
      CHECK(api->GetDimensionsCount(info, &rank));
      if (rank != 3) return 5;
      CHECK(api->GetDimensions(info, dims, 3));
      if (dims[0] != 1 || dims[2] != 1025) return 5;
      float* logits = NULL;
      CHECK(api->GetTensorMutableData(output, (void**)&logits));
      printf("{\"samples\":%d,\"seconds\":%.3f,\"token_ids\":[", lengths[run], seconds() - started);
      for (int64_t frame = 0; frame < dims[1]; ++frame) {
        int best = 0;
        for (int token = 1; token < 1025; ++token) {
          if (logits[frame * 1025 + token] > logits[frame * 1025 + best]) best = token;
        }
        printf("%s%d", frame ? "," : "", best);
      }
      printf("]}\n");
      api->ReleaseTensorTypeAndShapeInfo(info);
      api->ReleaseValue(output);
      api->ReleaseValue(input);
    }
    api->ReleaseMemoryInfo(memory);
    free(samples);
  }
  api->ReleaseSession(session);
  api->ReleaseSessionOptions(options);
  api->ReleaseEnv(env);
  printf("probe-complete\n");
  // Keep ORT loaded until process exit. Android's thread-local destructors
  // may still reference runtime code after the session/environment are closed.
  return 0;
}
