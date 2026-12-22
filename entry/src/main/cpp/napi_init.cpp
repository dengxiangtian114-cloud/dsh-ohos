#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <sys/mman.h>
#include <unistd.h>

#include "hilog/log.h"
#include "napi/native_api.h"
#include "native_buffer/buffer_common.h"
#include "native_window/buffer_handle.h"
#include "native_window/external_window.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x0000
#define LOG_TAG "PipDraw"

static napi_value MakeString(napi_env env, const std::string &s) {
    napi_value v = nullptr;
    napi_create_string_utf8(env, s.c_str(), s.size(), &v);
    return v;
}

// blit(surfaceId: string, width: number, height: number, rgba: ArrayBuffer | Uint8ClampedArray): string
// 把一张 RGBA 画面写进 ArkUI XComponent surface（PiP 窗的 typeNode XComponent 表面）。
static napi_value Blit(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    char sidBuf[64] = {0};
    size_t sidLen = 0;
    if (argc < 4 || napi_get_value_string_utf8(env, args[0], sidBuf, sizeof(sidBuf) - 1, &sidLen) != napi_ok) {
        return MakeString(env, "ERR args: need (surfaceId, w, h, pixels)");
    }
    uint32_t srcW = 0;
    uint32_t srcH = 0;
    napi_get_value_uint32(env, args[1], &srcW);
    napi_get_value_uint32(env, args[2], &srcH);

    const uint8_t *src = nullptr;
    size_t srcBytes = 0;
    bool isTypedArray = false;
    if (napi_is_typedarray(env, args[3], &isTypedArray) == napi_ok && isTypedArray) {
        napi_typedarray_type ttype;
        size_t tlen = 0;
        void *tdata = nullptr;
        napi_value ab = nullptr;
        size_t off = 0;
        napi_get_typedarray_info(env, args[3], &ttype, &tlen, &tdata, &ab, &off);
        src = static_cast<const uint8_t *>(tdata);
        srcBytes = tlen;
    } else {
        void *adata = nullptr;
        size_t alen = 0;
        if (napi_get_arraybuffer_info(env, args[3], &adata, &alen) == napi_ok) {
            src = static_cast<const uint8_t *>(adata);
            srcBytes = alen;
        }
    }
    if (src == nullptr || srcW == 0 || srcH == 0 || srcBytes < static_cast<size_t>(srcW) * srcH * 4) {
        return MakeString(env, "ERR pixels: need w*h*4 RGBA bytes");
    }

    uint64_t surfaceId = strtoull(sidBuf, nullptr, 10);
    if (surfaceId == 0) {
        return MakeString(env, std::string("ERR surfaceId: ") + sidBuf);
    }

    OHNativeWindow *window = nullptr;
    int32_t rc = OH_NativeWindow_CreateNativeWindowFromSurfaceId(surfaceId, &window);
    if (rc != 0 || window == nullptr) {
        char msg[128];
        snprintf(msg, sizeof(msg), "ERR create rc=%d surface=%s", rc, sidBuf);
        return MakeString(env, msg);
    }

    OHNativeWindowBuffer *buf = nullptr;
    int32_t fenceFd = -1;
    int32_t req = OH_NativeWindow_NativeWindowRequestBuffer(window, &buf, &fenceFd);
    int32_t geo = -1;
    if (req != 0 || buf == nullptr) {
        // 首次 surface 还没配置几何尺寸时，按画面像素设置几何再要一次。
        geo = OH_NativeWindow_NativeWindowHandleOpt(window, SET_BUFFER_GEOMETRY,
                                                    static_cast<int32_t>(srcW), static_cast<int32_t>(srcH));
        int32_t fmt = OH_NativeWindow_NativeWindowHandleOpt(window, SET_FORMAT, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
        OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG, "retry request geo=%{public}d fmt=%{public}d", geo, fmt);
        fenceFd = -1;
        req = OH_NativeWindow_NativeWindowRequestBuffer(window, &buf, &fenceFd);
    }
    if (req != 0 || buf == nullptr) {
        char msg[128];
        snprintf(msg, sizeof(msg), "ERR request rc=%d buf=%p", req, static_cast<void *>(buf));
        OH_NativeWindow_DestroyNativeWindow(window);
        return MakeString(env, msg);
    }

    BufferHandle *handle = OH_NativeWindow_GetBufferHandleFromNative(buf);
    if (handle == nullptr) {
        OH_NativeWindow_NativeWindowAbortBuffer(window, buf);
        OH_NativeWindow_DestroyNativeWindow(window);
        return MakeString(env, "ERR handle null");
    }

    int32_t dstW = handle->width;
    int32_t dstH = handle->height;
    if (dstW <= 0) {
        dstW = static_cast<int32_t>(srcW);
    }
    if (dstH <= 0) {
        dstH = static_cast<int32_t>(srcH);
    }
    int32_t stride = handle->stride > 0 ? handle->stride : dstW;
    int32_t format = handle->format;
    size_t bufSize = handle->size > 0 ? static_cast<size_t>(handle->size) : 0;
    // stride 在不同设备/版本可能是「像素」也可能是「字节」；按 buffer 实际大小判断并夹紧，绝不越界写。
    size_t rowBytes = static_cast<size_t>(stride) * 4;
    if (bufSize > 0 && rowBytes * static_cast<size_t>(dstH) > bufSize) {
        if (static_cast<size_t>(stride) * static_cast<size_t>(dstH) <= bufSize) {
            rowBytes = static_cast<size_t>(stride);
        } else {
            rowBytes = bufSize / static_cast<size_t>(dstH);
        }
    }
    if (bufSize > 0 && rowBytes > 0) {
        int32_t maxRows = static_cast<int32_t>(bufSize / rowBytes);
        if (dstH > maxRows) {
            dstH = maxRows;
        }
    }
    int32_t maxCols = static_cast<int32_t>(rowBytes / 4);
    if (dstW > maxCols) {
        dstW = maxCols;
    }

    void *mapped = mmap(handle->virAddr, static_cast<size_t>(handle->size), PROT_READ | PROT_WRITE,
                        MAP_SHARED, handle->fd, 0);
    if (mapped == MAP_FAILED) {
        char msg[128];
        snprintf(msg, sizeof(msg), "ERR mmap fd=%d size=%d errno=%d", handle->fd, handle->size, errno);
        OH_NativeWindow_NativeWindowAbortBuffer(window, buf);
        OH_NativeWindow_DestroyNativeWindow(window);
        return MakeString(env, msg);
    }

    bool swapRB = false;
    bool keepAlpha = true;
    switch (format) {
        case NATIVEBUFFER_PIXEL_FMT_RGBA_8888:
            break;
        case NATIVEBUFFER_PIXEL_FMT_BGRA_8888:
            swapRB = true;
            break;
        case NATIVEBUFFER_PIXEL_FMT_RGBX_8888:
            keepAlpha = false;
            break;
        case NATIVEBUFFER_PIXEL_FMT_BGRX_8888:
            swapRB = true;
            keepAlpha = false;
            break;
        default:
            // 大多数设备 surface 默认 BGRA_8888；未知格式按 BGRA 试写，日志里记录真实 format。
            swapRB = true;
            break;
    }

    uint8_t *dst = static_cast<uint8_t *>(mapped);
    for (int32_t y = 0; y < dstH; y++) {
        int32_t sy = static_cast<int32_t>(static_cast<int64_t>(y) * srcH / dstH);
        const uint8_t *srow = src + static_cast<size_t>(sy) * srcW * 4;
        uint8_t *drow = dst + static_cast<size_t>(y) * rowBytes;
        for (int32_t x = 0; x < dstW; x++) {
            int32_t sx = static_cast<int32_t>(static_cast<int64_t>(x) * srcW / dstW);
            const uint8_t *p = srow + static_cast<size_t>(sx) * 4;
            uint8_t *q = drow + static_cast<size_t>(x) * 4;
            q[0] = swapRB ? p[2] : p[0];
            q[1] = p[1];
            q[2] = swapRB ? p[0] : p[2];
            q[3] = keepAlpha ? p[3] : 255;
        }
    }
    munmap(mapped, static_cast<size_t>(handle->size));

    Region region;
    region.rects = nullptr;
    region.rectNumber = 0;
    int32_t fr = OH_NativeWindow_NativeWindowFlushBuffer(window, buf, fenceFd, region);
    OH_NativeWindow_DestroyNativeWindow(window);

    char msg[256];
    snprintf(msg, sizeof(msg),
             "%s src=%ux%u dst=%dx%d stride=%d fmt=%d swapRB=%d alpha=%d req=%d geo=%d flush=%d",
             fr == 0 ? "OK" : "ERR flush", srcW, srcH, dstW, dstH, stride, format, swapRB ? 1 : 0,
             keepAlpha ? 1 : 0, req, geo, fr);
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN, LOG_TAG, "blit surface=%{public}s %{public}s",
                 sidBuf, msg);
    return MakeString(env, msg);
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"blit", nullptr, Blit, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module demoModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "pipdraw",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterPipDrawModule(void) {
    napi_module_register(&demoModule);
}
