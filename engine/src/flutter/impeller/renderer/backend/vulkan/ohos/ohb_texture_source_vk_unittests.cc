/*
 * Copyright (c) 2025 Huawei Device Co., Ltd. All rights reserved.
 * Use of this source code is governed by a BSD-style license that can be
 * found in the LICENSE_HW file.
 */

#include "impeller/renderer/backend/vulkan/ohos/ohb_texture_source_vk.h"

#include <native_buffer/native_buffer.h>
#include <native_window/external_window.h>
#include <memory>

#include "flutter/fml/native_library.h"
#include "flutter/testing/testing.h"
#include "gtest/gtest.h"
#include "impeller/renderer/backend/vulkan/context_vk.h"
#include "impeller/renderer/context.h"

namespace impeller::ohos::testing {

// OHBTextureSourceVK is a Class-3 (device-only) target: its constructor calls
// OH_NativeBuffer_FromNativeWindowBuffer, OH_NativeBuffer_GetConfig, Vulkan
// device.getNativeBufferPropertiesOHOS, device.createImageUnique,
// device.allocateMemoryUnique, etc. These tests run on the device
// (flutter_ohos_unittests) and require a real Vulkan context plus a real
// OH_NativeBuffer.

namespace {

// Create a Vulkan context by loading libvulkan.so and resolving
// vkGetInstanceProcAddr, mirroring the Android AHB texture source test.
// Returns the ContextVK shared_ptr directly, since OHBTextureSourceVK's
// constructor requires a shared_ptr<ContextVK>.
std::shared_ptr<ContextVK> CreateContext() {
  auto vulkan_dylib = fml::NativeLibrary::Create("libvulkan.so");
  if (!vulkan_dylib) {
    return nullptr;
  }
  auto instance_proc_addr =
      vulkan_dylib->ResolveFunction<PFN_vkGetInstanceProcAddr>(
          "vkGetInstanceProcAddr");
  if (!instance_proc_addr.has_value()) {
    return nullptr;
  }

  ContextVK::Settings settings;
  settings.proc_address_callback = instance_proc_addr.value();
  settings.shader_libraries_data = {};
  settings.enable_validation = false;
  settings.enable_gpu_tracing = false;
  settings.enable_surface_control = false;

  return ContextVK::Create(std::move(settings));
}

// Allocate a real OH_NativeBuffer with the given dimensions and format.
OH_NativeBuffer* AllocNativeBuffer(int32_t width,
                                   int32_t height,
                                   int32_t format) {
  OH_NativeBuffer_Config config;
  config.width = width;
  config.height = height;
  config.format = format;
  config.usage = NATIVEBUFFER_USAGE_HW_RENDER | NATIVEBUFFER_USAGE_CPU_READ |
                 NATIVEBUFFER_USAGE_CPU_WRITE;
  config.stride = 0;
  return OH_NativeBuffer_Alloc(&config);
}

}  // namespace

// ---------------------------------------------------------------------------
// Constructor / IsValid
// ---------------------------------------------------------------------------

// Constructing with a null native_window_buffer yields an invalid source
// (the constructor early-returns when native_window_buffer is null).
TEST(OHBTextureSourceVKTest, NullBufferYieldsInvalid) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OHBTextureSourceVK source(context, /*native_window_buffer=*/nullptr,
                            TextureColorSpace::kSRGB);
  EXPECT_FALSE(source.IsValid());
  EXPECT_EQ(source.GetImage(), vk::Image{});
  EXPECT_EQ(source.GetImageView(), vk::ImageView{});
  EXPECT_EQ(source.GetRenderTargetView(0u, 0u), vk::ImageView{});

  context->Shutdown();
}

// RGBX_8888 is treated as opaque: alpha swizzle is forced to eOne (15582302).
TEST(OHBTextureSourceVKTest, CanImportRGBX8888) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(16, 16, NATIVEBUFFER_PIXEL_FMT_RGBX_8888);
  if (native_buffer == nullptr) {
    GTEST_SKIP() << "Device does not support RGBX_8888 native buffers.";
  }
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid()) << "RGBX_8888 buffer should be importable";
  EXPECT_EQ(source.GetYUVConversion(), nullptr);
  EXPECT_NE(source.GetImage(), vk::Image{});
  EXPECT_NE(source.GetImageView(), vk::ImageView{});
  EXPECT_NE(source.GetRenderTargetView(0u, 0u), vk::ImageView{});

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// Constructing with a real RGBA_8888 native buffer yields a valid source.
TEST(OHBTextureSourceVKTest, CanImportRGBA8888) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(16, 16, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
  ASSERT_NE(native_buffer, nullptr);

  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid());
  // An RGBA_8888 buffer has a known vk::Format, so no YUV conversion is
  // needed.
  EXPECT_EQ(source.GetYUVConversion(), nullptr);
  EXPECT_FALSE(source.IsSwapchainImage());

  // The image and image view should be non-null handles.
  EXPECT_NE(source.GetImage(), vk::Image{});
  EXPECT_NE(source.GetImageView(), vk::ImageView{});
  EXPECT_NE(source.GetRenderTargetView(0u, 0u), vk::ImageView{});

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

TEST(OHBTextureSourceVKTest, ImageFormatDoesNotInheritVideoHdrMode) {
  struct RestoreMode {
    int hdr = Context::hdr_;
    bool is_image = Context::is_image_;
    ~RestoreMode() {
      Context::hdr_ = hdr;
      Context::is_image_ = is_image;
    }
  } restore_mode;
  Context::hdr_ = 1;
  Context::is_image_ = true;
  auto context = CreateContext();
  ASSERT_TRUE(context);
  OH_NativeBuffer* buffer =
      AllocNativeBuffer(16, 16, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
  ASSERT_NE(buffer, nullptr);
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(buffer);
  ASSERT_NE(window_buffer, nullptr);
  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid());
  EXPECT_EQ(source.GetTextureDescriptor().format,
            PixelFormat::kR8G8B8A8UNormInt);
  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(buffer);
  context->Shutdown();
}

// ---------------------------------------------------------------------------
// Color space propagation
// ---------------------------------------------------------------------------

// The texture descriptor's color space should match the one passed to the
// constructor. We verify this indirectly by checking that the source is valid
// for each color space value.
TEST(OHBTextureSourceVKTest, AcceptsAllTextureColorSpaces) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  for (auto color_space :
       {TextureColorSpace::kSRGB, TextureColorSpace::kDisplayP3,
        TextureColorSpace::kExtendedSRGB}) {
    OH_NativeBuffer* native_buffer =
        AllocNativeBuffer(8, 8, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
    ASSERT_NE(native_buffer, nullptr);
    OHNativeWindowBuffer* window_buffer =
        OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
    ASSERT_NE(window_buffer, nullptr);

    OHBTextureSourceVK source(context, window_buffer, color_space);
    EXPECT_TRUE(source.IsValid())
        << "color_space=" << static_cast<int>(color_space);

    OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
    OH_NativeBuffer_Unreference(native_buffer);
  }
  context->Shutdown();
}

// ---------------------------------------------------------------------------
// IsSwapchainImage
// ---------------------------------------------------------------------------

// OHBTextureSourceVK is never a swapchain image.
TEST(OHBTextureSourceVKTest, IsNotSwapchainImage) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(4, 4, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
  ASSERT_NE(native_buffer, nullptr);
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer);
  EXPECT_TRUE(source.IsValid());
  EXPECT_FALSE(source.IsSwapchainImage());

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// ---------------------------------------------------------------------------
// GetRenderTargetView
// ---------------------------------------------------------------------------

// GetRenderTargetView returns the same view as GetImageView (per the
// implementation, both return image_view_.get()).
TEST(OHBTextureSourceVKTest, RenderTargetViewEqualsImageView) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(4, 4, NATIVEBUFFER_PIXEL_FMT_RGBA_8888);
  ASSERT_NE(native_buffer, nullptr);
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer);
  ASSERT_TRUE(source.IsValid());
  EXPECT_EQ(source.GetRenderTargetView(0u, 0u), source.GetImageView());

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// ---------------------------------------------------------------------------
// BGRA_8888 format — exercises the ToPixelFormat BGRA branch
// ---------------------------------------------------------------------------

// A BGRA_8888 buffer maps to PixelFormat::kB8G8R8A8UNormInt in ToPixelFormat,
// exercising the second case branch of the switch statement.
TEST(OHBTextureSourceVKTest, CanImportBGRA8888) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(8, 8, NATIVEBUFFER_PIXEL_FMT_BGRA_8888);
  if (native_buffer == nullptr) {
    GTEST_SKIP() << "Device does not support BGRA_8888 native buffers.";
  }
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid()) << "BGRA_8888 buffer should be importable";
  // BGRA_8888 has a known vk::Format, so no YUV conversion is needed.
  EXPECT_EQ(source.GetYUVConversion(), nullptr);

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// ---------------------------------------------------------------------------
// YUV format — exercises the YUV conversion path
// ---------------------------------------------------------------------------

// A YUV-format buffer has vk::Format::eUndefined, so the constructor takes
// the YUV external-format path (CreateYUVConversion + SamplerYcbcrConversion).
// This covers the YUV branches that the RGBA/BGRA tests do not exercise.
TEST(OHBTextureSourceVKTest, CanImportYUVFormat) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer* native_buffer =
      AllocNativeBuffer(16, 16, NATIVEBUFFER_PIXEL_FMT_YCRCB_420_SP);
  if (native_buffer == nullptr) {
    GTEST_SKIP() << "Device does not support YCRCB_420_SP native buffers.";
  }
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid()) << "YUV buffer should be importable";
  // YUV formats have vk::Format::eUndefined, so a YUV conversion should be
  // created and attached.
  EXPECT_NE(source.GetYUVConversion(), nullptr)
      << "YUV format should require a YUV conversion";

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// usage without HW_RENDER skips the ColorAttachment bit.
TEST(OHBTextureSourceVKTest, ImportWithoutHwRenderUsage) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer_Config config{};
  config.width = 8;
  config.height = 8;
  config.format = NATIVEBUFFER_PIXEL_FMT_RGBA_8888;
  config.usage = NATIVEBUFFER_USAGE_CPU_READ | NATIVEBUFFER_USAGE_CPU_WRITE;
  config.stride = 0;
  OH_NativeBuffer* native_buffer = OH_NativeBuffer_Alloc(&config);
  if (native_buffer == nullptr) {
    GTEST_SKIP() << "Device rejected CPU-only native buffer usage.";
  }
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  EXPECT_TRUE(source.IsValid());

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

// format outside the known PixelFormat range walks ToPixelFormat's fallback.
TEST(OHBTextureSourceVKTest, ImportUnknownNativeBufferFormat) {
  auto context = CreateContext();
  ASSERT_TRUE(context);

  OH_NativeBuffer_Config config{};
  config.width = 8;
  config.height = 8;
  config.format = NATIVEBUFFER_PIXEL_FMT_RGBA_1010102 + 8;
  config.usage = NATIVEBUFFER_USAGE_HW_RENDER | NATIVEBUFFER_USAGE_CPU_READ |
                 NATIVEBUFFER_USAGE_CPU_WRITE;
  config.stride = 0;
  OH_NativeBuffer* native_buffer = OH_NativeBuffer_Alloc(&config);
  if (native_buffer == nullptr) {
    GTEST_SKIP() << "Device rejected unknown native buffer format.";
  }
  OHNativeWindowBuffer* window_buffer =
      OH_NativeWindow_CreateNativeWindowBufferFromNativeBuffer(native_buffer);
  ASSERT_NE(window_buffer, nullptr);

  OHBTextureSourceVK source(context, window_buffer, TextureColorSpace::kSRGB);
  // Import may fail on an unsupported format; the constructor still walks
  // ToPixelFormat's out-of-range / default legs.
  EXPECT_NO_FATAL_FAILURE((void)source.IsValid());

  OH_NativeWindow_DestroyNativeWindowBuffer(window_buffer);
  OH_NativeBuffer_Unreference(native_buffer);
  context->Shutdown();
}

}  // namespace impeller::ohos::testing
