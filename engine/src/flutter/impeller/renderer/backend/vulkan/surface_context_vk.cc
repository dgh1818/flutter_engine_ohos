// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "impeller/renderer/backend/vulkan/surface_context_vk.h"

#include "flutter/fml/trace_event.h"
#include "impeller/core/runtime_types.h"
#include "impeller/renderer/backend/vulkan/command_pool_vk.h"
#include "impeller/renderer/backend/vulkan/context_vk.h"
#include "impeller/renderer/backend/vulkan/swapchain/khr/khr_swapchain_vk.h"
#include "impeller/renderer/surface.h"

namespace impeller {

#ifdef FML_OS_OHOS
bool SurfaceContextVK::IsHlgPresentation() const {
  return swapchain_ && swapchain_->IsValid() &&
         swapchain_->GetSurfaceColorSpace() == vk::ColorSpaceKHR::eHdr10HlgEXT;
}

namespace {

ColorSpace GetTargetColorSpaceForSurface(vk::ColorSpaceKHR color_space) {
  switch (color_space) {
    case vk::ColorSpaceKHR::eHdr10St2084EXT:
    case vk::ColorSpaceKHR::eHdr10HlgEXT:
      return ColorSpace::kExtendedSRGB;
    case vk::ColorSpaceKHR::eDisplayP3NonlinearEXT:
      return ColorSpace::kDisplayP3;
    default:
      return ColorSpace::kSRGB;
  }
}

}  // namespace
#endif

SurfaceContextVK::SurfaceContextVK(const std::shared_ptr<ContextVK>& parent)
    : Context(parent->GetFlags()), parent_(parent) {}

SurfaceContextVK::~SurfaceContextVK() = default;

Context::BackendType SurfaceContextVK::GetBackendType() const {
  return parent_->GetBackendType();
}

std::string SurfaceContextVK::DescribeGpuModel() const {
  return parent_->DescribeGpuModel();
}

bool SurfaceContextVK::IsValid() const {
  return parent_->IsValid();
}

std::shared_ptr<Allocator> SurfaceContextVK::GetResourceAllocator() const {
  return parent_->GetResourceAllocator();
}

std::shared_ptr<ShaderLibrary> SurfaceContextVK::GetShaderLibrary() const {
  return parent_->GetShaderLibrary();
}

std::shared_ptr<SamplerLibrary> SurfaceContextVK::GetSamplerLibrary() const {
  return parent_->GetSamplerLibrary();
}

std::shared_ptr<PipelineLibrary> SurfaceContextVK::GetPipelineLibrary() const {
  return parent_->GetPipelineLibrary();
}

std::shared_ptr<CommandBuffer> SurfaceContextVK::CreateCommandBuffer() const {
  return parent_->CreateCommandBuffer();
}

std::shared_ptr<CommandQueue> SurfaceContextVK::GetCommandQueue() const {
  return parent_->GetCommandQueue();
}

const std::shared_ptr<const Capabilities>& SurfaceContextVK::GetCapabilities()
    const {
  return parent_->GetCapabilities();
}

std::shared_ptr<const IdleWaiter> SurfaceContextVK::GetIdleWaiter() const {
  return parent_->GetIdleWaiter();
}

void SurfaceContextVK::Shutdown() {
  parent_->Shutdown();
}

bool SurfaceContextVK::SetWindowSurface(vk::UniqueSurfaceKHR surface,
                                        const ISize& size) {
  parent_->SetIsPreload(is_preload_);
  auto swapchain = SwapchainVK::Create(parent_, std::move(surface), size);
#ifdef FML_OS_OHOS
  if (swapchain && swapchain->IsValid()) {
    SetTargetColorSpace(
        GetTargetColorSpaceForSurface(swapchain->GetSurfaceColorSpace()));
  }
#endif
  return SetSwapchain(std::move(swapchain));
}

void SurfaceContextVK::TeardownSwapchain() {
  // When background the application, tear down the swapchain to release memory
  // from the images. When returning to the foreground, SetWindowSurface will be
  // called which will re-create the swapchain.
  swapchain_.reset();
}

bool SurfaceContextVK::SetSwapchain(std::shared_ptr<SwapchainVK> swapchain) {
  if (!swapchain || !swapchain->IsValid()) {
    VALIDATION_LOG << "Invalid swapchain.";
    return false;
  }
  swapchain_changed_ = true;
  swapchain_ = std::move(swapchain);
  return true;
}

bool SurfaceContextVK::HasValidSwapchain() const {
  return swapchain_ && swapchain_->IsValid();
}

void SurfaceContextVK::ClearSwapchain() {
  swapchain_changed_ = true;
  swapchain_ = nullptr;
}

std::unique_ptr<Surface> SurfaceContextVK::AcquireNextSurface() {
  TRACE_EVENT0("impeller", __FUNCTION__);
  auto surface = swapchain_ ? swapchain_->AcquireNextDrawable() : nullptr;
  if (!surface) {
    return nullptr;
  }
#ifdef FML_OS_OHOS
  if (swapchain_) {
    const ColorSpace target_color_space =
        GetTargetColorSpaceForSurface(swapchain_->GetSurfaceColorSpace());
    if (target_color_space != GetTargetColorSpace()) {
      SetTargetColorSpace(target_color_space);
      swapchain_changed_ = true;
    }
  }
#endif
  MarkFrameEnd();
  return surface;
}

void SurfaceContextVK::MarkFrameEnd() {
  if (auto pipeline_library = parent_->GetPipelineLibrary()) {
    impeller::PipelineLibraryVK::Cast(*pipeline_library)
        .DidAcquireSurfaceFrame();
  }
  parent_->DisposeThreadLocalCachedResources();
  parent_->GetResourceAllocator()->DebugTraceMemoryStatistics();
}

int SurfaceContextVK::GetCurrentImageIndex() {
  if (swapchain_) {
    return swapchain_->GetCurrentImageIndex();
  }
  return -1;
}

int SurfaceContextVK::GetImagesCount() {
  if (swapchain_) {
    return swapchain_->GetImagesCount();
  }
  return -1;
}

void SurfaceContextVK::SetRenderArea(std::optional<IRect> area) {
  if (swapchain_) {
    swapchain_->SetRenderArea(area);
  }
}

void SurfaceContextVK::UpdateSurfaceSize(const ISize& size) const {
  swapchain_changed_ = true;
  swapchain_->UpdateSurfaceSize(size);
}

#ifdef FML_OS_OHOS
vk::UniqueSurfaceKHR SurfaceContextVK::CreateOHOSSurface(
    OHNativeWindow* window) const {
  if (!parent_->GetInstance()) {
    VALIDATION_LOG << "createSurface get null instance";
    return vk::UniqueSurfaceKHR{VK_NULL_HANDLE};
  }
  static PFN_vkCreateSurfaceOHOS vkCreateSurfaceOHOS =
      (PFN_vkCreateSurfaceOHOS)parent_->GetInstance().getProcAddr(
          "vkCreateSurfaceOHOS");
  if (!vkCreateSurfaceOHOS) {
    VALIDATION_LOG << "missing vkCreateSurfaceOHOS extension";
    return vk::UniqueSurfaceKHR{VK_NULL_HANDLE};
  }
  const VkSurfaceCreateInfoOHOS surfaceCreateInfo{
      (VkStructureType)VK_STRUCTURE_TYPE_SURFACE_CREATE_INFO_OHOS, nullptr, 0,
      window};
  VkSurfaceKHR surface = VK_NULL_HANDLE;
  if (vkCreateSurfaceOHOS(parent_->GetInstance(), &surfaceCreateInfo, nullptr,
                          &surface) != VK_SUCCESS) {
    VALIDATION_LOG << "vkCreateSurfaceOHOS get failed";
    return vk::UniqueSurfaceKHR{VK_NULL_HANDLE};
  }
  return vk::UniqueSurfaceKHR(surface, parent_->GetInstance());
}
#endif  // FML_OS_OHOS

const vk::Device& SurfaceContextVK::GetDevice() const {
  return parent_->GetDevice();
}

void SurfaceContextVK::InitializeCommonlyUsedShadersIfNeeded() const {
  parent_->InitializeCommonlyUsedShadersIfNeeded();
}

void SurfaceContextVK::DisposeThreadLocalCachedResources() {
  parent_->DisposeThreadLocalCachedResources();
}

const std::shared_ptr<ContextVK>& SurfaceContextVK::GetParent() const {
  return parent_;
}

bool SurfaceContextVK::EnqueueCommandBuffer(
    std::shared_ptr<CommandBuffer> command_buffer) {
  return parent_->EnqueueCommandBuffer(std::move(command_buffer));
}

bool SurfaceContextVK::FlushCommandBuffers() {
  return parent_->FlushCommandBuffers();
}

bool SurfaceContextVK::FinishQueue() {
  GetIdleWaiter()->WaitIdle();
  return true;
}

bool SurfaceContextVK::SubmitOnscreen(
    std::shared_ptr<CommandBuffer> cmd_buffer) {
  swapchain_->AddFinalCommandBuffer(std::move(cmd_buffer));
  return true;
}

RuntimeStageBackend SurfaceContextVK::GetRuntimeStageBackend() const {
  return parent_->GetRuntimeStageBackend();
}

}  // namespace impeller
