#ifndef TEXTURE_H
#define TEXTURE_H

#include "vulkan/vulkan_type.inl"
#include "texture.h"
#include <common/assets.h>

namespace Asset
{
	struct Image;
}

namespace Renderer
{
	class VulkanTexture
	{
	public:
		VulkanTexture(VulkanType* vulkan_type, VkFormat format = VK_FORMAT_R8G8B8A8_SRGB);
		~VulkanTexture();
		void Bind();
		void UploadData(const Asset::Image& data);
		void UpdateToDescripterSet(VkDescriptorSet descriptor_set, int dest_binding);
		void Cleanup();
		void TransitionImageLayout(VkFormat format, VkImageLayout old_layout, VkImageLayout new_layout, uint32_t mip_levels);
		void GenerateMipMaps(VkFormat image_format, int32_t tex_width, int32_t tex_height, uint32_t mip_levels);
		VkDescriptorImageInfo GetImageInfo() const;
	private:
		VulkanType* vulkan_type = nullptr;
		uint32_t width_{ 0 };
		uint32_t height_{ 0 };

		VkImage image_ = VK_NULL_HANDLE;
		VmaAllocation allocation_;
		VkImageView image_view_;
		VkSampler sampler_;

		VkFormat format_;
	};
}


#endif !TEXTURE_H
