#include "CLlamaBridge.h"

#include <ggml-backend.h>
#include <llama.h>

#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

struct LTP_Llama {
    struct llama_model * model;
    struct llama_context * context;
    const struct llama_vocab * vocab;
};

typedef struct LTP_GenerationParams {
    int max_tokens;
    float temperature;
    int top_k;
    float top_p;
    LTP_LlamaCancelCallback cancel_callback;
    void * cancel_context;
} LTP_GenerationParams;

static char * ltp_strdup(const char * value) {
    if (value == NULL) {
        return NULL;
    }

    size_t length = strlen(value);
    char * copy = (char *) malloc(length + 1);
    if (copy == NULL) {
        return NULL;
    }

    memcpy(copy, value, length + 1);
    return copy;
}

static void ltp_set_error(char ** error_out, const char * value) {
    if (error_out == NULL) {
        return;
    }
    *error_out = ltp_strdup(value);
}

static int ltp_is_cancelled(LTP_LlamaCancelCallback cancel_callback, void * cancel_context) {
    return cancel_callback != NULL && cancel_callback(cancel_context) != 0;
}

static void ltp_load_backends(void) {
    Dl_info info;
    if (dladdr((const void *) &ltp_llama_create, &info) != 0 && info.dli_fname != NULL) {
        char executable_dir[PATH_MAX];
        snprintf(executable_dir, sizeof(executable_dir), "%s", info.dli_fname);
        char * last_slash = strrchr(executable_dir, '/');
        if (last_slash != NULL) {
            *last_slash = '\0';

            char frameworks_dir[PATH_MAX];
            snprintf(frameworks_dir, sizeof(frameworks_dir), "%s/../Frameworks", executable_dir);
            ggml_backend_load_all_from_path(frameworks_dir);
        }
    }

    ggml_backend_load_all();
}

static int ltp_append(char ** output, size_t * length, size_t * capacity, const char * value, size_t value_length) {
    if (value_length == 0) {
        return 0;
    }

    if (*length + value_length + 1 > *capacity) {
        size_t next_capacity = *capacity == 0 ? 256 : *capacity;
        while (*length + value_length + 1 > next_capacity) {
            next_capacity *= 2;
        }

        char * resized = (char *) realloc(*output, next_capacity);
        if (resized == NULL) {
            return -1;
        }
        *output = resized;
        *capacity = next_capacity;
    }

    memcpy(*output + *length, value, value_length);
    *length += value_length;
    (*output)[*length] = '\0';
    return 0;
}

static int ltp_is_ascii_whitespace(char value) {
    return value == ' ' || value == '\n' || value == '\r' || value == '\t' || value == '\f' || value == '\v';
}

static int ltp_text_is_all_whitespace(const char * value, size_t value_length) {
    for (size_t i = 0; i < value_length; i++) {
        if (!ltp_is_ascii_whitespace(value[i])) {
            return 0;
        }
    }
    return 1;
}

static int ltp_output_has_non_whitespace(const char * value, size_t value_length) {
    if (value == NULL) {
        return 0;
    }
    for (size_t i = 0; i < value_length; i++) {
        if (!ltp_is_ascii_whitespace(value[i])) {
            return 1;
        }
    }
    return 0;
}

LTP_Llama * ltp_llama_create(LTP_LlamaConfig config, char ** error_out) {
    if (error_out != NULL) {
        *error_out = NULL;
    }

    if (config.model_path == NULL || access(config.model_path, R_OK) != 0) {
        ltp_set_error(error_out, "Model file is missing or not readable.");
        return NULL;
    }

    llama_backend_init();
    ltp_load_backends();

    struct llama_model_params model_params = llama_model_default_params();
    model_params.n_gpu_layers = config.gpu_layers;
    model_params.use_mmap = true;
    model_params.check_tensors = false;

    struct llama_model * model = llama_model_load_from_file(config.model_path, model_params);
    if (model == NULL) {
        ltp_set_error(error_out, "llama_model_load_from_file failed.");
        return NULL;
    }

    struct llama_context_params context_params = llama_context_default_params();
    context_params.n_ctx = config.context_size > 0 ? (uint32_t) config.context_size : 4096;
    context_params.n_batch = config.batch_size > 0 ? (uint32_t) config.batch_size : 1024;
    context_params.n_ubatch = config.batch_size > 0 ? (uint32_t) config.batch_size : 1024;
    context_params.n_threads = config.threads > 0 ? config.threads : 0;
    context_params.n_threads_batch = config.threads > 0 ? config.threads : 0;
    context_params.no_perf = true;

    struct llama_context * context = llama_init_from_model(model, context_params);
    if (context == NULL) {
        llama_model_free(model);
        ltp_set_error(error_out, "llama_init_from_model failed.");
        return NULL;
    }

    LTP_Llama * handle = (LTP_Llama *) calloc(1, sizeof(LTP_Llama));
    if (handle == NULL) {
        llama_free(context);
        llama_model_free(model);
        ltp_set_error(error_out, "Unable to allocate llama handle.");
        return NULL;
    }

    handle->model = model;
    handle->context = context;
    handle->vocab = llama_model_get_vocab(model);
    return handle;
}

void ltp_llama_destroy(LTP_Llama * handle) {
    if (handle == NULL) {
        return;
    }

    if (handle->context != NULL) {
        llama_free(handle->context);
    }
    if (handle->model != NULL) {
        llama_model_free(handle->model);
    }

    free(handle);
}

static char * ltp_generate_from_prompt(
    LTP_Llama * handle,
    const char * prompt,
    LTP_GenerationParams params,
    char ** error_out
) {
    int max_tokens = params.max_tokens;
    float temperature = params.temperature;
    int top_k = params.top_k;
    float top_p = params.top_p;
    LTP_LlamaCancelCallback cancel_callback = params.cancel_callback;
    void * cancel_context = params.cancel_context;

    if (error_out != NULL) {
        *error_out = NULL;
    }

    if (handle == NULL || handle->context == NULL || handle->vocab == NULL || prompt == NULL) {
        ltp_set_error(error_out, "Llama engine is not loaded.");
        return NULL;
    }

    if (ltp_is_cancelled(cancel_callback, cancel_context)) {
        ltp_set_error(error_out, "Generation cancelled.");
        return NULL;
    }

    int prompt_length = (int) strlen(prompt);
    int token_capacity = prompt_length + 32;
    if (token_capacity < 256) {
        token_capacity = 256;
    }

    llama_token * tokens = (llama_token *) calloc((size_t) token_capacity, sizeof(llama_token));
    if (tokens == NULL) {
        ltp_set_error(error_out, "Unable to allocate prompt token buffer.");
        return NULL;
    }

    int n_tokens = llama_tokenize(handle->vocab, prompt, prompt_length, tokens, token_capacity, true, true);
    if (n_tokens < 0) {
        token_capacity = -n_tokens;
        llama_token * resized = (llama_token *) realloc(tokens, (size_t) token_capacity * sizeof(llama_token));
        if (resized == NULL) {
            free(tokens);
            ltp_set_error(error_out, "Unable to resize prompt token buffer.");
            return NULL;
        }
        tokens = resized;
        n_tokens = llama_tokenize(handle->vocab, prompt, prompt_length, tokens, token_capacity, true, true);
    }

    if (n_tokens <= 0) {
        free(tokens);
        ltp_set_error(error_out, "Prompt tokenization failed.");
        return NULL;
    }

    if (ltp_is_cancelled(cancel_callback, cancel_context)) {
        free(tokens);
        ltp_set_error(error_out, "Generation cancelled.");
        return NULL;
    }

    uint32_t n_ctx = llama_n_ctx(handle->context);
    int room_for_generation = max_tokens > 0 ? max_tokens : 16;
    if (n_tokens + room_for_generation >= (int) n_ctx) {
        int keep = (int) n_ctx - room_for_generation - 1;
        if (keep <= 0) {
            free(tokens);
            ltp_set_error(error_out, "Prompt is too long for the configured context.");
            return NULL;
        }
        memmove(tokens, tokens + (n_tokens - keep), (size_t) keep * sizeof(llama_token));
        n_tokens = keep;
    }

    llama_memory_clear(llama_get_memory(handle->context), true);

    if (ltp_is_cancelled(cancel_callback, cancel_context)) {
        free(tokens);
        ltp_set_error(error_out, "Generation cancelled.");
        return NULL;
    }

    struct llama_batch prompt_batch = llama_batch_get_one(tokens, n_tokens);
    if (llama_decode(handle->context, prompt_batch) != 0) {
        free(tokens);
        ltp_set_error(error_out, "llama_decode failed for prompt.");
        return NULL;
    }

    struct llama_sampler_chain_params sampler_params = llama_sampler_chain_default_params();
    sampler_params.no_perf = true;

    struct llama_sampler * sampler = llama_sampler_chain_init(sampler_params);
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(top_k > 0 ? top_k : 20));
    llama_sampler_chain_add(sampler, llama_sampler_init_top_p(top_p > 0.0f ? top_p : 0.9f, 1));
    llama_sampler_chain_add(sampler, llama_sampler_init_temp(temperature > 0.0f ? temperature : 0.2f));
    llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));

    char * output = NULL;
    size_t output_length = 0;
    size_t output_capacity = 0;
    int limit = max_tokens > 0 ? max_tokens : 16;

    for (int i = 0; i < limit; i++) {
        if (ltp_is_cancelled(cancel_callback, cancel_context)) {
            llama_sampler_free(sampler);
            free(tokens);
            free(output);
            ltp_set_error(error_out, "Generation cancelled.");
            return NULL;
        }

        llama_token token = llama_sampler_sample(sampler, handle->context, -1);
        if (llama_vocab_is_eog(handle->vocab, token)) {
            break;
        }

        llama_sampler_accept(sampler, token);

        char piece[256];
        int piece_length = llama_token_to_piece(handle->vocab, token, piece, (int) sizeof(piece), 0, false);
        if (piece_length < 0) {
            int needed = -piece_length;
            char * dynamic_piece = (char *) calloc((size_t) needed + 1, sizeof(char));
            if (dynamic_piece == NULL) {
                llama_sampler_free(sampler);
                free(tokens);
                free(output);
                ltp_set_error(error_out, "Unable to allocate token piece buffer.");
                return NULL;
            }
            piece_length = llama_token_to_piece(handle->vocab, token, dynamic_piece, needed, 0, false);
            if (piece_length > 0 &&
                !(output_length == 0 && ltp_text_is_all_whitespace(dynamic_piece, (size_t) piece_length)) &&
                ltp_append(&output, &output_length, &output_capacity, dynamic_piece, (size_t) piece_length) != 0) {
                free(dynamic_piece);
                llama_sampler_free(sampler);
                free(tokens);
                free(output);
                ltp_set_error(error_out, "Unable to append generated text.");
                return NULL;
            }
            free(dynamic_piece);
        } else if (piece_length > 0) {
            if (!(output_length == 0 && ltp_text_is_all_whitespace(piece, (size_t) piece_length)) &&
                ltp_append(&output, &output_length, &output_capacity, piece, (size_t) piece_length) != 0) {
                llama_sampler_free(sampler);
                free(tokens);
                free(output);
                ltp_set_error(error_out, "Unable to append generated text.");
                return NULL;
            }
        }

        if (output_length > 0 &&
            output[output_length - 1] == '\n' &&
            ltp_output_has_non_whitespace(output, output_length)) {
            break;
        }

        struct llama_batch next_batch = llama_batch_get_one(&token, 1);
        if (ltp_is_cancelled(cancel_callback, cancel_context)) {
            llama_sampler_free(sampler);
            free(tokens);
            free(output);
            ltp_set_error(error_out, "Generation cancelled.");
            return NULL;
        }
        if (llama_decode(handle->context, next_batch) != 0) {
            llama_sampler_free(sampler);
            free(tokens);
            free(output);
            ltp_set_error(error_out, "llama_decode failed during generation.");
            return NULL;
        }
    }

    llama_sampler_free(sampler);
    free(tokens);

    if (output == NULL) {
        output = ltp_strdup("");
    }

    return output;
}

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
) {
    LTP_GenerationParams params = {
        .max_tokens = max_tokens,
        .temperature = temperature,
        .top_k = top_k,
        .top_p = top_p,
        .cancel_callback = cancel_callback,
        .cancel_context = cancel_context,
    };
    return ltp_generate_from_prompt(handle, prompt, params, error_out);
}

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
) {
    if (error_out != NULL) {
        *error_out = NULL;
    }

    if (handle == NULL || handle->model == NULL || user_prompt == NULL) {
        ltp_set_error(error_out, "Llama engine is not loaded.");
        return NULL;
    }

    const char * tmpl = llama_model_chat_template(handle->model, NULL);
    if (tmpl == NULL || tmpl[0] == '\0') {
        tmpl = "gemma";
    }

    llama_chat_message messages[2];
    size_t message_count = 0;

    if (system_prompt != NULL && system_prompt[0] != '\0') {
        messages[message_count++] = (llama_chat_message) {
            .role = "system",
            .content = system_prompt,
        };
    }

    messages[message_count++] = (llama_chat_message) {
        .role = "user",
        .content = user_prompt,
    };

    int total_chars = 0;
    for (size_t i = 0; i < message_count; i++) {
        total_chars += (int) strlen(messages[i].content);
    }

    int buffer_size = total_chars * 4 + 512;
    if (buffer_size < 1024) {
        buffer_size = 1024;
    }

    char * formatted = (char *) calloc((size_t) buffer_size, sizeof(char));
    if (formatted == NULL) {
        ltp_set_error(error_out, "Unable to allocate chat template buffer.");
        return NULL;
    }

    int formatted_length = llama_chat_apply_template(
        tmpl,
        messages,
        message_count,
        true,
        formatted,
        buffer_size
    );
    if (formatted_length > buffer_size) {
        char * resized = (char *) realloc(formatted, (size_t) formatted_length + 1);
        if (resized == NULL) {
            free(formatted);
            ltp_set_error(error_out, "Unable to resize chat template buffer.");
            return NULL;
        }
        formatted = resized;
        memset(formatted, 0, (size_t) formatted_length + 1);
        buffer_size = formatted_length + 1;
        formatted_length = llama_chat_apply_template(
            tmpl,
            messages,
            message_count,
            true,
            formatted,
            buffer_size
        );
    }

    if (formatted_length < 0) {
        free(formatted);
        ltp_set_error(error_out, "Failed to apply the model chat template.");
        return NULL;
    }

    LTP_GenerationParams params = {
        .max_tokens = max_tokens,
        .temperature = temperature,
        .top_k = top_k,
        .top_p = top_p,
        .cancel_callback = cancel_callback,
        .cancel_context = cancel_context,
    };
    char * output = ltp_generate_from_prompt(handle, formatted, params, error_out);
    free(formatted);
    return output;
}

void ltp_llama_free_string(char * value) {
    free(value);
}
