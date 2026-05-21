#ifndef CLLAMA_BRIDGE_H
#define CLLAMA_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LTP_Llama LTP_Llama;
typedef int (*LTP_LlamaCancelCallback)(void * context);

typedef struct LTP_LlamaConfig {
    const char * model_path;
    int context_size;
    int batch_size;
    int gpu_layers;
    int threads;
} LTP_LlamaConfig;

LTP_Llama * ltp_llama_create(LTP_LlamaConfig config, char ** error_out);
void ltp_llama_destroy(LTP_Llama * handle);

char * ltp_llama_generate(
    LTP_Llama * handle,
    const char * prompt,
    int max_tokens,
    float temperature,
    int top_k,
    float top_p,
    LTP_LlamaCancelCallback cancel_callback,
    void * cancel_context,
    char ** error_out
);

char * ltp_llama_generate_chat(
    LTP_Llama * handle,
    const char * system_prompt,
    const char * user_prompt,
    int max_tokens,
    float temperature,
    int top_k,
    float top_p,
    LTP_LlamaCancelCallback cancel_callback,
    void * cancel_context,
    char ** error_out
);

void ltp_llama_free_string(char * value);

#ifdef __cplusplus
}
#endif

#endif
