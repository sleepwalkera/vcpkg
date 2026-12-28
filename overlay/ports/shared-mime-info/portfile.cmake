set(VCPKG_POLICY_EMPTY_INCLUDE_FOLDER enabled)

# [TEMP] freedesktop GitLab currently serves the cached bzip2 archive for
# .tar.gz requests too (GitLab archive cache bug), so fetch the same
# upstream 2.5.1 archive (.tar.bz2) from distro mirrors instead.
vcpkg_download_distfile(
    ARCHIVE
    URLS
        "https://distfiles.gentoo.org/distfiles/2f/shared-mime-info-${VERSION}.tar.bz2"
        "https://distfiles.macports.org/shared-mime-info/shared-mime-info-${VERSION}.tar.bz2"
        "https://gitlab.freedesktop.org/xdg/shared-mime-info/-/archive/${VERSION}/shared-mime-info-${VERSION}.tar.bz2"
    FILENAME "shared-mime-info-${VERSION}.tar.bz2"
    SHA512 042b8e6e54d93b19e34624b30d2ba2808e068bf68d9138103f41f077e805e0de1cfb7a519b643adbe329818ee685506239e918bce169565a0809cf01ccc68ddf
)
vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

set(VCPKG_BUILD_TYPE release)  # only data

vcpkg_add_to_path("${CURRENT_HOST_INSTALLED_DIR}/tools/libxml2")

# msgfmt can't deal with drive letters on Windows, so we need to use a relative data dir
file(RELATIVE_PATH GETTEXTDATADIRREL "${CURRENT_BUILDTREES_DIR}/${TARGET_TRIPLET}" "${SOURCE_PATH}/data")
set(ENV{GETTEXTDATADIR} "${GETTEXTDATADIRREL}")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        -Dupdate-mimedb=false
        -Dbuild-spec=false
        -Dbuild-tools=false
        -Dbuild-translations=false
        -Dbuild-tests=false
)

vcpkg_install_meson()

vcpkg_fixup_pkgconfig()

vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING")
