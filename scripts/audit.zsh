#!/bin/zsh
# Non-destructive PhotoKit, entitlement, Info.plist, and Mach-O linkage auditor
# for AlbumMint.
#
# Usage:
#   scripts/audit.zsh --self-test
#   scripts/audit.zsh --audit-sources <repo_root>
#   scripts/audit.zsh --audit-app <app_bundle>
set -euo pipefail

ALLOWED_WRITER_FILE="Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift"

ALLOWED_SELECTORS=$'addAssets:\nchangeRequestForAssetCollection:\ncreationRequestForAssetCollectionWithTitle:\nperformChanges:completionHandler:'
ALLOWED_WRITE_CLASSES=$'_OBJC_CLASS_$_PHAssetCollectionChangeRequest'

SELECTOR_PATTERN='(deleteAssets:|deleteAssetCollections:|deleteCollectionLists:|performChanges:completionHandler:|performChanges:|performChangesAndWait:|creationRequestForAsset[A-Za-z0-9_:]*|creationRequestForCollectionList[A-Za-z0-9_:]*|changeRequestForAsset[A-Za-z0-9_:]*|changeRequestForCollectionList[A-Za-z0-9_:]*|addAssets:|removeAssets:|removeAssetsAtIndexes:|replaceAssetsAtIndexes:withAssets:|moveAssetsAtIndexes:toIndex:|insertAssets:atIndexes:|setFavorite:|setHidden:|setCreationDate:|setLocation:|setContentEditingOutput:)'
FORBIDDEN_CLASS_PATTERN='(_OBJC_CLASS_\$_PHAssetChangeRequest|_OBJC_CLASS_\$_PHAssetCollectionChangeRequest|_OBJC_CLASS_\$_PHCollectionListChangeRequest|_OBJC_CLASS_\$_PHAssetCreationRequest|_sqlite3_open)'

strip_swift_comments() {
    local file="$1"
    # Preserve string literals while removing /* ... */ block comments and // line comments.
    /usr/bin/perl -0777 -pe 's{("(?:\\.|[^"\\])*")|/\*.*?\*/|//[^\n]*}{defined($1) ? $1 : ""}gse' "$file"
}

audit_sources() {
    local root="${1:A}"
    local fail=0

    local -a files
    files=(
        "$root"/Sources/AlbumMintCore/**/*.swift(N)
        "$root"/Sources/AlbumMintPhotoKit/**/*.swift(N)
        "$root"/Sources/AlbumMintApp/**/*.swift(N)
    )

    if (( ${#files[@]} == 0 )); then
        echo "No Swift source files found under $root/Sources/{AlbumMintCore,AlbumMintPhotoKit,AlbumMintApp}" >&2
        return 1
    fi

    local rel stripped collapsed filtered_add_assets
    for f in "${files[@]}"; do
        rel="${f#$root/}"
        stripped="$(strip_swift_comments "$f")"
        collapsed="$(print -r -- "$stripped" | /usr/bin/tr '\n' ' ')"

        # Globally forbidden everywhere, including inside PhotoKitAlbumWriter.swift.
        if print -r -- "$collapsed" | /usr/bin/grep -Eq 'deleteAssets|deleteAssetCollections|deleteCollectionLists|removeAssets|removeAssetsAtIndexes|replaceAssetsAtIndexes|replaceAssets[[:space:]]*\(at:|moveAssetsAtIndexes|moveAssets[[:space:]]*\(at:|insertAssets|setFavorite|setHidden|setCreationDate|setLocation|setContentEditingOutput|performChangesAndWait|PHAssetChangeRequest|PHCollectionListChangeRequest|PHAssetCreationRequest|creationRequestForAssetFromImage|creationRequestForAssetFromVideo|creationRequestForAsset[[:space:]]*\(|\.(isFavorite|isHidden)[[:space:]]*=|Photos\.sqlite|sqlite3_open|value\(forKey:[[:space:]]*"fileSize"'; then
            echo "Forbidden PhotoKit/database API in $rel" >&2
            fail=1
        fi

        if [[ "$rel" != "$ALLOWED_WRITER_FILE" ]]; then
            # Outside PhotoKitAlbumWriter.swift: forbid raw PhotoKit write APIs.
            if print -r -- "$collapsed" | /usr/bin/grep -Eq 'performChanges[[:space:]]*(\(|\{)|PHAssetCollectionChangeRequest|creationRequestForAssetCollection|creationRequestForCollectionList|changeRequestForAsset|changeRequestForCollectionList'; then
                echo "Unauthorized PhotoKit write API outside $ALLOWED_WRITER_FILE: $rel" >&2
                fail=1
            fi

            # Allow pure-Swift calls/declarations `.addAssets(assetIDs:` and `func addAssets(assetIDs:`
            # (single-line or multi-line), while forbidding raw PhotoKit `addAssets(_:)` calls.
            filtered_add_assets="$(print -r -- "$collapsed" | /usr/bin/sed -E 's/(\.|func[[:space:]]+)addAssets[[:space:]]*\([[:space:]]*assetIDs://g')"
            if print -r -- "$filtered_add_assets" | /usr/bin/grep -Eq '(^|[^A-Za-z0-9_])addAssets[[:space:]]*\('; then
                echo "Unauthorized raw PhotoKit addAssets call outside $ALLOWED_WRITER_FILE: $rel" >&2
                fail=1
            fi
        fi
    done

    return $fail
}

audit_selector_lists() {
    local selectors="$1"
    local classes="$2"

    selectors="$(print -r -- "$selectors" | /usr/bin/sed '/^$/d' | /usr/bin/sort -u)"
    classes="$(print -r -- "$classes" | /usr/bin/sed '/^$/d' | /usr/bin/sort -u)"

    local expected_sel expected_cls
    expected_sel="$(print -r -- "$ALLOWED_SELECTORS" | /usr/bin/sort -u)"
    expected_cls="$(print -r -- "$ALLOWED_WRITE_CLASSES" | /usr/bin/sort -u)"

    if [[ "$selectors" != "$expected_sel" ]]; then
        echo "Binary PhotoKit write selectors did not match AlbumMint allowlist!" >&2
        echo "Expected:" >&2
        print -r -- "$expected_sel" >&2
        echo "Actual:" >&2
        print -r -- "$selectors" >&2
        return 1
    fi

    if [[ "$classes" != "$expected_cls" ]]; then
        echo "Binary PhotoKit write classes did not match AlbumMint allowlist!" >&2
        echo "Expected:" >&2
        print -r -- "$expected_cls" >&2
        echo "Actual:" >&2
        print -r -- "$classes" >&2
        return 1
    fi

    return 0
}

audit_entitlements_xml() {
    local xml="$1"
    local collapsed
    collapsed="$(print -r -- "$xml" | /usr/bin/tr '\n' ' ')"

    local required_key
    for required_key in \
        'com.apple.security.app-sandbox' \
        'com.apple.security.personal-information.photos-library' \
        'com.apple.security.network.client'
    do
        if ! print -r -- "$collapsed" | /usr/bin/grep -Eq "<key>${required_key}</key>[[:space:]]*<true[[:space:]]*/>"; then
            echo "Missing or non-true entitlement: ${required_key}" >&2
            return 1
        fi
    done

    if print -r -- "$collapsed" | /usr/bin/grep -Eq 'com\.apple\.security\.(network\.server|files\.|temporary-exception|automation)'; then
        echo "Forbidden entitlement detected (network.server / files.* / temporary-exception / automation)" >&2
        return 1
    fi

    return 0
}

audit_info_plist() {
    local plist_path="$1"
    [[ -f "$plist_path" ]] || { echo "Missing Info.plist: $plist_path" >&2; return 1; }

    local bid usage
    bid="$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist_path" 2>/dev/null || true)"
    if [[ "$bid" != "com.balzana.AlbumMint" ]]; then
        echo "Unexpected CFBundleIdentifier: '${bid}' (expected 'com.balzana.AlbumMint')" >&2
        return 1
    fi

    usage="$(/usr/bin/plutil -extract NSPhotoLibraryUsageDescription raw "$plist_path" 2>/dev/null || true)"
    if [[ -z "${usage// }" ]]; then
        echo "Missing or empty NSPhotoLibraryUsageDescription in Info.plist" >&2
        return 1
    fi

    return 0
}

audit_binary() {
    local bin="$1"

    if ! /usr/bin/otool -L "$bin" | /usr/bin/grep -Fq '/AVKit.framework/'; then
        echo "Missing direct /AVKit.framework/ linkage in $bin" >&2
        return 1
    fi

    if /usr/bin/strings "$bin" | /usr/bin/grep -Fq 'Photos.sqlite'; then
        echo "Forbidden Photos.sqlite string found in binary" >&2
        return 1
    fi

    local meth_sel ov_sel nm_sel all_sel classes
    meth_sel="$(/usr/bin/otool -v -s __TEXT __objc_methname "$bin" | /usr/bin/awk '{print $2}' | /usr/bin/grep -E "^${SELECTOR_PATTERN}$" || true)"
    ov_sel="$(/usr/bin/otool -ov "$bin" | /usr/bin/grep -Eo "${SELECTOR_PATTERN}" || true)"
    nm_sel="$(/usr/bin/nm -u "$bin" | /usr/bin/sed -n 's/.*_objc_msgSend\$//p' | /usr/bin/grep -E "^${SELECTOR_PATTERN}$" || true)"
    all_sel="$(printf '%s\n%s\n%s\n' "$meth_sel" "$ov_sel" "$nm_sel" | /usr/bin/sed '/^$/d' | /usr/bin/sort -u)"
    classes="$(/usr/bin/nm -u "$bin" | /usr/bin/grep -Eo "${FORBIDDEN_CLASS_PATTERN}" | /usr/bin/sort -u || true)"

    audit_selector_lists "$all_sel" "$classes"
}

audit_app() {
    local app="$1"
    local bin="$app/Contents/MacOS/AlbumMint"

    [[ -x "$bin" ]] || { echo "Missing executable: $bin" >&2; return 1; }
    audit_info_plist "$app/Contents/Info.plist"

    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 \
        || { echo "codesign verification failed for $app" >&2; return 1; }

    local ent_xml
    ent_xml="$(/usr/bin/codesign -d --entitlements - --xml "$app" 2>/dev/null)"
    audit_entitlements_xml "$ent_xml"
    audit_binary "$bin"
}

run_self_test() {
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/albummint-audit-test.XXXXXX")"
    trap "rm -rf ${(q)tmp}" EXIT

    reset_valid_tree() {
        rm -rf "$tmp/Sources"
        mkdir -p \
            "$tmp/Sources/AlbumMintCore" \
            "$tmp/Sources/AlbumMintPhotoKit" \
            "$tmp/Sources/AlbumMintApp"

        cat > "$tmp/Sources/AlbumMintCore/Models.swift" <<'SWIFT'
import Foundation
public struct PhotoItem: Sendable {
    public let id: String
    // Comment mentioning deleteAssets: and setHidden: must be ignored safely.
    /* Block comment mentioning
       PHAssetChangeRequest and removeAssets: must also be ignored. */
    public let homepage: String = "https://example.com"
}
SWIFT
        cat > "$tmp/Sources/AlbumMintPhotoKit/PhotoLibraryService.swift" <<'SWIFT'
import Foundation
public protocol PhotoLibraryService: Sendable {
    func addAssets(assetIDs: [String], toAlbum title: String) async throws -> Int
}
public struct DemoService: PhotoLibraryService {
    public func addAssets(assetIDs: [String], toAlbum title: String) async throws -> Int {
        assetIDs.count
    }
}
SWIFT
        cat > "$tmp/Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift" <<'SWIFT'
import Photos
public enum PhotoKitAlbumWriter {
    static func createAndAdd(_ album: PHAssetCollection, _ batch: NSArray) {
        PHPhotoLibrary.shared().performChanges({
            let createReq = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Mint")
            createReq.addAssets(batch)
            PHAssetCollectionChangeRequest(for: album)?.addAssets(batch)
        }, completionHandler: nil)
    }
}
SWIFT
        cat > "$tmp/Sources/AlbumMintApp/SafeUI.swift" <<'SWIFT'
import AlbumMintPhotoKit
struct SafeUI {
    func run(_ service: PhotoLibraryService) async throws {
        _ = try await service.addAssets(assetIDs: ["a"], toAlbum: "Trip")
        _ = try await service.addAssets(
            assetIDs: ["b", "c"],
            toAlbum: "Trip"
        )
    }
}
SWIFT
    }

    # 1. Valid source tree passes
    reset_valid_tree
    audit_sources "$tmp" || { echo "Self-test 1 failed: valid tree rejected" >&2; return 1; }

    # 2. Unauthorized PhotoKit writes outside PhotoKitAlbumWriter.swift fail
    local rogue_outside
    for rogue_outside in \
        'PHPhotoLibrary.shared().performChanges { }' \
        'PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "X")' \
        'PHAssetCollectionChangeRequest(for: album)' \
        'request.addAssets(batch)' \
        'addAssets(batch)'
    do
        reset_valid_tree
        print -r -- "$rogue_outside" > "$tmp/Sources/AlbumMintApp/Rogue.swift"
        if audit_sources "$tmp" 2>/dev/null; then
            echo "Self-test 2 failed: rogue write outside writer was not caught: $rogue_outside" >&2
            return 1
        fi
    done

    # 3. Globally forbidden APIs fail everywhere, including inside PhotoKitAlbumWriter.swift
    local forbidden_snippet
    for forbidden_snippet in \
        'PHAssetChangeRequest.deleteAssets(batch)' \
        'PHAssetCollectionChangeRequest.deleteAssetCollections(batch)' \
        'PHCollectionListChangeRequest.deleteCollectionLists(batch)' \
        'request.removeAssets(batch)' \
        'request.removeAssets(at: idx)' \
        'request.replaceAssets(at: idx, withAssets: batch)' \
        'request.moveAssets(at: idx, to: 0)' \
        'request.insertAssets(batch, at: idx)' \
        'request.setFavorite(true)' \
        'request.setHidden(true)' \
        'request.setCreationDate(Date())' \
        'request.setLocation(nil)' \
        'request.isFavorite = true' \
        'request.isHidden = true' \
        'PHPhotoLibrary.shared().performChangesAndWait { }' \
        'PHAssetCreationRequest.forAsset()' \
        'let p = "Photos.sqlite"' \
        'sqlite3_open(path, &db)' \
        'asset.value(forKey: "fileSize")'
    do
        reset_valid_tree
        print -r -- "$forbidden_snippet" >> "$tmp/Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift"
        if audit_sources "$tmp" 2>/dev/null; then
            echo "Self-test 3 failed: globally forbidden API not caught: $forbidden_snippet" >&2
            return 1
        fi
    done

    # 4. Selector pattern coverage & Mach-O allowlist checks
    local matched_allowed
    matched_allowed="$(print -r -- "$ALLOWED_SELECTORS" | /usr/bin/grep -E "^${SELECTOR_PATTERN}$" | /usr/bin/sort -u)"
    if [[ "$matched_allowed" != "$(print -r -- "$ALLOWED_SELECTORS" | /usr/bin/sort -u)" ]]; then
        echo "Self-test 4a failed: SELECTOR_PATTERN does not cover all ALLOWED_SELECTORS" >&2
        return 1
    fi

    local forbidden_sel
    for forbidden_sel in \
        'deleteAssets:' \
        'deleteAssetCollections:' \
        'deleteCollectionLists:' \
        'removeAssets:' \
        'removeAssetsAtIndexes:' \
        'replaceAssetsAtIndexes:withAssets:' \
        'moveAssetsAtIndexes:toIndex:' \
        'insertAssets:atIndexes:' \
        'setFavorite:' \
        'setHidden:' \
        'setCreationDate:' \
        'setLocation:' \
        'performChangesAndWait:'
    do
        if ! print -r -- "$forbidden_sel" | /usr/bin/grep -Eq "^${SELECTOR_PATTERN}$"; then
            echo "Self-test 4b failed: SELECTOR_PATTERN missed forbidden selector $forbidden_sel" >&2
            return 1
        fi
    done

    audit_selector_lists "$ALLOWED_SELECTORS" "$ALLOWED_WRITE_CLASSES" || {
        echo "Self-test 4c failed: valid AlbumMint allowlist rejected" >&2; return 1
    }

    for forbidden_sel in 'deleteAssets:' 'removeAssets:' 'setHidden:' 'setLocation:' 'setCreationDate:'; do
        if audit_selector_lists "${ALLOWED_SELECTORS}"$'\n'"${forbidden_sel}" "$ALLOWED_WRITE_CLASSES" 2>/dev/null; then
            echo "Self-test 4d failed: forbidden selector $forbidden_sel not caught" >&2
            return 1
        fi
    done

    if audit_selector_lists "$ALLOWED_SELECTORS" "${ALLOWED_WRITE_CLASSES}"$'\n_OBJC_CLASS_$_PHAssetChangeRequest' 2>/dev/null; then
        echo "Self-test 4e failed: forbidden class PHAssetChangeRequest not caught" >&2
        return 1
    fi

    # 5. Entitlements validation
    local good_ent='<plist><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.personal-information.photos-library</key><true/><key>com.apple.security.network.client</key><true/></dict></plist>'
    local bad_false='<plist><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.personal-information.photos-library</key><true/><key>com.apple.security.network.client</key><false/></dict></plist>'
    local bad_missing_net='<plist><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.personal-information.photos-library</key><true/></dict></plist>'
    local bad_server='<plist><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.personal-information.photos-library</key><true/><key>com.apple.security.network.client</key><true/><key>com.apple.security.network.server</key><true/></dict></plist>'
    local bad_files='<plist><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.personal-information.photos-library</key><true/><key>com.apple.security.network.client</key><true/><key>com.apple.security.files.user-selected.read-write</key><true/></dict></plist>'

    audit_entitlements_xml "$good_ent" || { echo "Self-test 5a failed: valid entitlements rejected" >&2; return 1; }
    for bad_ent in "$bad_false" "$bad_missing_net" "$bad_server" "$bad_files"; do
        if audit_entitlements_xml "$bad_ent" 2>/dev/null; then
            echo "Self-test 5b failed: invalid entitlements accepted" >&2
            return 1
        fi
    done

    # 6. Info.plist validation
    cat > "$tmp/GoodInfo.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.balzana.AlbumMint</string>
    <key>NSPhotoLibraryUsageDescription</key><string>Non-destructive album creation.</string>
</dict></plist>
PLIST
    cat > "$tmp/BadIdInfo.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.example.Wrong</string>
    <key>NSPhotoLibraryUsageDescription</key><string>Desc</string>
</dict></plist>
PLIST
    cat > "$tmp/MissingUsageInfo.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.balzana.AlbumMint</string>
</dict></plist>
PLIST

    audit_info_plist "$tmp/GoodInfo.plist" || { echo "Self-test 6a failed: valid Info.plist rejected" >&2; return 1; }
    if audit_info_plist "$tmp/BadIdInfo.plist" 2>/dev/null; then
        echo "Self-test 6b failed: wrong CFBundleIdentifier accepted" >&2; return 1
    fi
    if audit_info_plist "$tmp/MissingUsageInfo.plist" 2>/dev/null; then
        echo "Self-test 6c failed: missing NSPhotoLibraryUsageDescription accepted" >&2; return 1
    fi

    echo "AlbumMint audit self-tests passed"
}

case "${1:-}" in
    --self-test)
        run_self_test
        ;;
    --audit-sources)
        audit_sources "${2:?repo root required}"
        ;;
    --audit-app)
        audit_app "${2:?app bundle path required}"
        ;;
    *)
        echo "Usage: $0 [--self-test | --audit-sources <repo_root> | --audit-app <app_bundle>]" >&2
        exit 2
        ;;
esac
