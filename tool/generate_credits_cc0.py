#!/usr/bin/env python3
"""Generates assets/CREDITS-CC0.md documenting every CC0 source file and packed
runtime asset with:
1. Source page URL (GitHub CC0 repository page, exact file URL, and upstream entry URL),
2. Verbatim copied license text from each source page / kit License.txt / CC0 1.0 legal code,
3. Exact SHA-256 digest verified on disk.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import urllib.parse

ROOT = Path(__file__).resolve().parent.parent
CC0 = ROOT / "third_party" / "cc0"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def extract_upstream_source_url(repo_slug: str, remote_path: str) -> str:
    readme = CC0 / "_licenses" / repo_slug / "README.md"
    if not readme.is_file():
        return f"https://github.com/zuujis-cc0/{repo_slug}"
    text = readme.read_text(encoding="utf-8")
    pack_dir = remote_path.split("/")[0]
    m = re.search(rf'href="{re.escape(pack_dir)}"[\s\S]{{0,420}}?href="(https://[^"]+)"', text)
    if m:
        return m.group(1)
    if repo_slug.startswith("ambientcg-"):
        mat_id = pack_dir.split("_")[0]
        return f"https://ambientcg.com/view?id={mat_id}"
    return f"https://github.com/zuujis-cc0/{repo_slug}"


def extract_readme_license_header(repo_slug: str) -> str:
    readme = CC0 / "_licenses" / repo_slug / "README.md"
    lines = readme.read_text(encoding="utf-8").splitlines()
    header = []
    for ln in lines[:12]:
        if ln.strip().startswith("|"):
            break
        header.append(ln)
    return "\n".join(header).strip()


def main() -> None:
    model_prov = json.loads((CC0 / "models_provenance.json").read_text())
    tex_prov = json.loads((CC0 / "textures_provenance.json").read_text())
    aud_prov = json.loads((CC0 / "audio_provenance.json").read_text())
    all_prov = model_prov + tex_prov + aud_prov

    prov_by_local = {row["local"]: row for row in all_prov}
    repos = sorted({row["repo"] for row in all_prov})

    out: list[str] = []
    out.append("# CREDITS — CC0 1.0 Universal Assets\n")
    out.append(
        "Todos os modelos 3D, texturas de superfície e efeitos sonoros/música integrados nesta "
        "atualização provêm exclusivamente de pacotes de autoria humana dedicados ao domínio público "
        "sob **CC0 1.0 Universal (`CC0-1.0`)** (Kenney, Quaternius, ambientCG e coleções clássicas "
        "CC0 do OpenGameArt). Nenhum arquivo `CC-BY`, `MIT` ou gerado por IA marcado como CC0 foi incluído.\n"
    )
    out.append(
        "Nota de rede do ambiente de build: conexões diretas a `https://kenney.nl` e `https://quaternius.com` "
        "falharam com `curl: (35) OpenSSL SSL_connect: SSL_ERROR_SYSCALL`; os pacotes originais verificados "
        "por `SHA-256` (`MANIFEST.tsv` + `LICENSE` `CC0-1.0` + `License.txt` originais) foram obtidos a partir "
        "das páginas correspondentes no GitHub (`https://github.com/zuujis-cc0/...`) que declaram explicitamente "
        "`CC0 1.0 Universal`.\n"
    )

    # Section 1: Upstream raw CC0 files
    out.append("## 1. Arquivos-fonte CC0 brutos (`third_party/cc0/`)\n")
    out.append("| Arquivo local | Página de origem (download) | Página original do autor/pacote | Licença | SHA-256 |")
    out.append("| --- | --- | --- | --- | --- |")

    for local_path in sorted(prov_by_local.keys()):
        row = prov_by_local[local_path]
        disk_path = ROOT / local_path
        digest = sha256_file(disk_path)
        assert digest == row["sha256"], f"Digest mismatch for {local_path}"
        repo_slug = row["repo"].split("/")[-1]
        gh_page = row.get("github_url") or (
            f"https://github.com/zuujis-cc0/{repo_slug}/blob/main/"
            + "/".join(urllib.parse.quote(seg) for seg in row["repo_path"].split("/"))
        )
        orig_page = row.get("upstream") or extract_upstream_source_url(repo_slug, row["repo_path"])
        out.append(
            f"| `{local_path}` | {gh_page} | {orig_page} | CC0 1.0 Universal (`CC0-1.0`) | `{digest}` |"
        )

    # Also list license/provenance metadata files stored in third_party/cc0/
    out.append("\n### 1.1 Arquivos de licença e manifesto verificáveis em `third_party/cc0/`\n")
    out.append("| Arquivo local | Página de origem | Licença | SHA-256 |")
    out.append("| --- | --- | --- | --- |")
    for meta_file in sorted(CC0.rglob("*")):
        if not meta_file.is_file():
            continue
        rel = str(meta_file.relative_to(ROOT))
        if rel in prov_by_local:
            continue
        digest = sha256_file(meta_file)
        if rel.startswith("third_party/cc0/_licenses/"):
            parts = Path(rel).parts
            rslug, fname = parts[3], parts[4]
            src_url = f"https://github.com/zuujis-cc0/{rslug}/blob/main/{fname}"
        else:
            src_url = "Gerado localmente a partir dos manifestos upstream `MANIFEST.tsv` (CC0 1.0)"
        out.append(f"| `{rel}` | {src_url} | CC0 1.0 Universal (`CC0-1.0`) | `{digest}` |")

    # Section 2: Packed runtime assets in assets/
    out.append("\n## 2. Arquivos empacotados de runtime (`assets/`)\n")
    runtime_sources = {
        "assets/models/island_world.glb": (
            "Terreno sincronizado com `Terrain.height` + vegetação 3D CC0: "
            "`kenney_survival/grass.glb` (https://github.com/zuujis-cc0/opengameart-kenney-3d-art), "
            "`quaternius_nature/Petal_1.obj` (https://github.com/zuujis-cc0/opengameart-quaternius-3d-art-2), "
            "`kenney_nature/plant_flatShort.glb` (https://github.com/zuujis-cc0/opengameart-kenney-3d-art) e `assets/textures/terrain.png`"
        ),
        "assets/models/environment_props.glb": (
            "Árvores, casas, telhados, escadas, baú, feno, ponte, torre, cercas e ilha do lobby CC0: "
            "Kenney (`kenney_nature`, `kenney_fantasy_town`, `kenney_survival`, `kenney_castle`, `kenney_retro_medieval`: "
            "https://github.com/zuujis-cc0/opengameart-kenney-3d-art) + Quaternius (`quaternius_village/Hay.obj`: "
            "https://github.com/zuujis-cc0/opengameart-quaternius-3d-art)"
        ),
        "assets/models/character_rig.glb": (
            "Personagem soldado CC0 `quaternius_character/Soldier_Male.obj` "
            "(https://github.com/zuujis-cc0/opengameart-quaternius-3d-art-2) + mochila `kenney_mini_characters/item-luggage.glb` "
            "e asa-delta `kenney_survival/tent-canvas.glb` (https://github.com/zuujis-cc0/opengameart-kenney-3d-art)"
        ),
        "assets/models/weapons_and_builds.glb": (
            "Armas e itens CC0: `AssaultRifle_1.obj`, `Shotgun_1.obj`, `SniperRifle_1.obj` "
            "(https://github.com/zuujis-cc0/opengameart-quaternius-3d-art-2), `FirstAidKit.obj` "
            "(https://github.com/zuujis-cc0/opengameart-quaternius-3d-art-2), `tool-pickaxe-upgraded.glb`, "
            "`grenade-a.glb` e construções `wall-wood.glb`, `wall-wood-doorway-square.glb`, `stairs-wood.glb`, `structure-floor.glb` "
            "(https://github.com/zuujis-cc0/opengameart-kenney-3d-art)"
        ),
        "assets/models/benchmark_5000.glb": (
            "Malha de benchmark de 5.000 triângulos montada com `kenney_nature/tree_oak.glb` e `rock_largeA.glb` "
            "(https://github.com/zuujis-cc0/opengameart-kenney-3d-art)"
        ),
        "assets/models/manifest.json": "Manifesto SHA-256 dos 5 pacotes `.glb` empacotados de fontes CC0 1.0",
        "assets/textures/grass.png": "https://github.com/zuujis-cc0/ambientcg-materials-grass/blob/main/Grass001_1K-JPG/Grass001_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Grass001)",
        "assets/textures/dirt.png": "https://github.com/zuujis-cc0/ambientcg-materials-ground/blob/main/Ground003_1K-JPG/Ground003_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Ground003)",
        "assets/textures/wood.png": "https://github.com/zuujis-cc0/ambientcg-materials-planks/blob/main/Planks003_1K-JPG/Planks003_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Planks003)",
        "assets/textures/stone.png": "https://github.com/zuujis-cc0/ambientcg-materials-rock/blob/main/Rock001_1K-JPG/Rock001_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Rock001)",
        "assets/textures/metal.png": "https://github.com/zuujis-cc0/ambientcg-materials-metal/blob/main/Metal001_1K-JPG/Metal001_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Metal001)",
        "assets/textures/fabric.png": "https://github.com/zuujis-cc0/ambientcg-materials-fabric/blob/main/Fabric004_1K-JPG/Fabric004_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Fabric004)",
        "assets/textures/skin.png": "https://github.com/zuujis-cc0/ambientcg-materials-leather/blob/main/Leather001_1K-JPG/Leather001_1K-JPG_Color.jpg (https://ambientcg.com/view?id=Leather001)",
        "assets/textures/terrain.png": "Mapa cromático da ilha derivado das paletas CC0 ambientCG (`Grass001`, `Ground003`, `Rock001`), sem textura de ruído e sem listras repetitivas",
        "assets/audio/rifle.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect-3/blob/main/rifle-shooting-sound-effect/qubodup-GunShot/wav/qubodup-GunShot.wav (https://opengameart.org/content/rifle-shooting-sound-effect)",
        "assets/audio/shotgun.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect-11/blob/main/shotgun-shoot-reload/shotty.wav (https://opengameart.org/content/shotgun-shoot-reload)",
        "assets/audio/pickaxe.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/rpg-sound-pack/RPG%20Sound%20Pack/inventory/chop.ogg",
        "assets/audio/hitmarker.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/51-ui-sound-effects-buttons-switches-and-clicks/UI_SFX_Set/click1.wav",
        "assets/audio/headshot.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/impact-sounds/Kenney%27s%20Impact%20Sounds/Audio/impactMetal_000.ogg",
        "assets/audio/kill.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/85-short-jingles/kenney_musicjingles/Audio%20%28Steel%29/jingles_STEEL00.ogg",
        "assets/audio/damage.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/sci-fi-sounds/kenney_scifisounds/Audio/lowFrequency_explosion_001.ogg",
        "assets/audio/shieldBreak.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect-12/blob/main/rpg-sound-effects/SoundEffects/BreakGlass_01.wav",
        "assets/audio/chest.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/rpg-sound-pack/RPG%20Sound%20Pack/inventory/handleCoins.ogg",
        "assets/audio/build.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/rpg-sound-pack/RPG%20Sound%20Pack/world/doorClose_1.ogg",
        "assets/audio/heal.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect-11/blob/main/rpg-magic-sound-effects-pack-35-files/RPG%20Magic%20Sound%20Effects%20Pack%20%28Free%20Version%29/Healing%20Magic/WAV/Healing%20Spell_10.wav",
        "assets/audio/jump.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect/blob/main/jump-sound-effects/avalanche_jump_sfx/jump.ogg",
        "assets/audio/step.wav": "https://github.com/zuujis-cc0/opengameart-kenney-sound-effect/blob/main/rpg-sound-pack/RPG%20Sound%20Pack/NPC/shade/footstep00.ogg",
        "assets/audio/storm.wav": "https://github.com/zuujis-cc0/opengameart-sound-effect-11/blob/main/rpg-magic-sound-effects-pack-35-files/RPG%20Magic%20Sound%20Effects%20Pack%20%28Free%20Version%29/Elemental%20Magic/WAV/Wind%20Spell%20Impact%201_s07.wav",
        "assets/audio/lobbyMusic.wav": "https://github.com/zuujis-cc0/opengameart-music-2/blob/main/rpg-music-pack-loop-able-ogg/05%20-%20Town.ogg",
        "assets/game-assets.json": "Manifesto SHA-256 das 8 texturas PNG e 15 áudios WAV derivados de fontes CC0 1.0",
    }

    out.append("| Arquivo empacotado | Origem CC0 | Licença | SHA-256 |")
    out.append("| --- | --- | --- | --- |")
    for rel_asset, origin_desc in runtime_sources.items():
        p = ROOT / rel_asset
        assert p.is_file(), f"Missing runtime asset: {rel_asset}"
        out.append(f"| `{rel_asset}` | {origin_desc} | CC0 1.0 Universal (`CC0-1.0`) | `{sha256_file(p)}` |")

    # Section 3: Copied license declarations from every source page & kit
    out.append("\n## 3. Textos de licença copiados das páginas de origem\n")
    out.append("### 3.1 Declarações de licença copiadas dos repositórios de origem (`README.md`)\n")
    for repo in repos:
        rslug = repo.split("/")[-1]
        out.append(f"#### Fonte: `https://github.com/zuujis-cc0/{rslug}`\n")
        out.append("```markdown")
        out.append(extract_readme_license_header(rslug))
        out.append("```\n")

    out.append("### 3.2 Textos `License.txt` copiados integralmente dos kits Kenney CC0\n")
    for lic_txt in sorted((CC0 / "models").glob("kenney_*/License.txt")):
        rel_lic = lic_txt.relative_to(ROOT)
        out.append(f"#### `{rel_lic}`\n")
        out.append("```text")
        out.append(lic_txt.read_text(encoding="utf-8", errors="replace").strip())
        out.append("```\n")

    out.append("### 3.3 Texto integral da licença `CC0 1.0 Universal` copiado do arquivo `LICENSE` das fontes\n")
    canonical_cc0 = (CC0 / "_licenses" / "opengameart-quaternius-3d-art" / "LICENSE").read_text(encoding="utf-8").strip()
    out.append("```text")
    out.append(canonical_cc0)
    out.append("```\n")

    credits_path = ROOT / "assets" / "CREDITS-CC0.md"
    credits_path.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(
        f"Wrote {credits_path.relative_to(ROOT)} ({credits_path.stat().st_size} bytes) covering "
        f"{len(prov_by_local)} raw CC0 files and {len(runtime_sources)} packed runtime files."
    )


if __name__ == "__main__":
    main()
