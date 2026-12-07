// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "impeller/entity/contents/filters/inputs/texture_filter_input.h"

#include <utility>

#include "impeller/core/formats.h"
#include "impeller/entity/contents/texture_contents.h"

namespace impeller {

TextureFilterInput::TextureFilterInput(std::shared_ptr<Texture> texture,
                                       Matrix local_transform)
    : texture_(std::move(texture)), local_transform_(local_transform) {}

TextureFilterInput::~TextureFilterInput() = default;

std::optional<Snapshot> TextureFilterInput::GetSnapshot(
    std::string_view label,
    const ContentContext& renderer,
    const Entity& entity,
    std::optional<Rect> coverage_limit,
    int32_t mip_count) const {
  const auto& descriptor = texture_->GetTextureDescriptor();
  if (TextureTransfer(descriptor.color_space) != 0 ||
      descriptor.color_range_limited) {
    // Filters expect working-space pixels, not encoded HLG/PQ samples.
    auto contents =
        TextureContents::MakeRect(Rect::MakeSize(texture_->GetSize()));
    contents->SetTexture(texture_);
    contents->SetSourceRect(Rect::MakeSize(texture_->GetSize()));
    auto snapshot =
        contents->RenderToSnapshot(renderer, Entity(),
                                   {.coverage_limit = std::nullopt,
                                    .sampler_descriptor = std::nullopt,
                                    .msaa_enabled = true,
                                    .mip_count = mip_count,
                                    .label = label});
    if (snapshot.has_value()) {
      snapshot->transform = GetTransform(entity) * snapshot->transform;
    }
    return snapshot;
  }
  auto snapshot =
      Snapshot{.texture = texture_, .transform = GetTransform(entity)};
  if (texture_->GetMipCount() > 1) {
    snapshot.sampler_descriptor.label = "TextureFilterInput Trilinear Sampler";
    snapshot.sampler_descriptor.mip_filter = MipFilter::kLinear;
  }
  return snapshot;
}

std::optional<Rect> TextureFilterInput::GetCoverage(
    const Entity& entity) const {
  return Rect::MakeSize(texture_->GetSize())
      .TransformBounds(GetTransform(entity));
}

Matrix TextureFilterInput::GetLocalTransform(const Entity& entity) const {
  return local_transform_;
}

}  // namespace impeller
