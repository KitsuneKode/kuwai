# shellcheck shell=sh

igpu_find() {
    IGPU_NODE="" IGPU_LIBVA="" IGPU_NVIDIA=""
    for igpu_rn in "${KUWAI_DEV_DRI:-/dev/dri}"/renderD*; do
        [ -e "$igpu_rn" ] || continue
        igpu_dev=${KUWAI_SYS_DRM:-/sys/class/drm}/${igpu_rn##*/}/device
        case $(cat "$igpu_dev/vendor" 2>/dev/null) in
            0x8086) igpu_va=iHD ;;
            0x1002) igpu_va=radeonsi ;;
            0x10de) IGPU_NVIDIA=$igpu_rn; continue ;;
            *) continue ;;
        esac
        [ -n "$IGPU_NODE" ] && continue
        IGPU_NODE=$igpu_rn IGPU_LIBVA=$igpu_va
    done
    [ -n "$IGPU_NODE" ]
}

igpu_compositor() {
    sed -n 's/^primary=//p' "${XDG_RUNTIME_DIR:-/nonexistent}/kuwai-gpu" 2>/dev/null | head -n 1 | grep . \
        || printf '%s\n' "${KUWAI_GPU_PRIMARY:-}"
}

igpu_hwdec() {
    if [ -n "$IGPU_NODE" ] && [ "$1" = nvidia ]; then
        printf 'hwdec=vaapi-copy vaapi-device=%s gpu-hwdec-interop=no' "$IGPU_NODE"
    elif [ -n "$IGPU_NODE" ]; then
        printf 'hwdec=vaapi,vaapi-copy vaapi-device=%s gpu-hwdec-interop=vaapi' "$IGPU_NODE"
    elif [ -n "$IGPU_NVIDIA" ]; then
        printf 'hwdec=nvdec-copy'
    else
        printf 'hwdec=no'
    fi
}

igpu_env() {
    [ -n "$IGPU_NODE" ] || return 0
    export LIBVA_DRIVER_NAME="$IGPU_LIBVA"
    export CUDA_VISIBLE_DEVICES=
    unset NVD_BACKEND __NV_PRIME_RENDER_OFFLOAD __VK_LAYER_NV_optimus
    [ "$1" = nvidia ] && return 0
    unset __GLX_VENDOR_LIBRARY_NAME
    igpu_mesa=${KUWAI_MESA_EGL:-/usr/share/glvnd/egl_vendor.d/50_mesa.json}
    if [ -f "$igpu_mesa" ]; then
        export __EGL_VENDOR_LIBRARY_FILENAMES="$igpu_mesa"
    fi
}
