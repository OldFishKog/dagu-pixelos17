#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from those products. Most specific first.
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

# Inherit some common PixelOS stuff (plus LineageOS tablet base).
$(call inherit-product, vendor/custom/config/common_full_tablet_wifionly.mk)

# Inherit from dagu device
$(call inherit-product, device/xiaomi/dagu/device.mk)

PRODUCT_CHARACTERISTICS := tablet

PRODUCT_NAME := custom_dagu
PRODUCT_DEVICE := dagu
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_BRAND := Xiaomi
PRODUCT_MODEL := 22081281AC

PRODUCT_GMS_CLIENTID_BASE := android-xiaomi
