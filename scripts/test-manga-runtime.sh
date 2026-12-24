#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/prepare-manga-interpreter.py
fixture_dir="$PWD/Tools/MangaRuntime/target/fixtures"
mkdir -p "$fixture_dir"
for file in tachiyomi-en.mangapill-v1.4.9.apk tachiyomi-all.akuma-v1.4.10.apk; do
  # prepare-manga-interpreter verifies this exact checkout and its patches.
  # Use its tracked fixtures instead of a second raw-CDN download; the SHA-256
  # checks below still validate every APK before it is executed.
  cp "Tools/MangaRuntime/target/patched-dexvm/fixtures/$file" "$fixture_dir/$file"
done
# Exact historical APK versions are offline test inputs, not app resources.
# The original per-file SHA-256 assertions below remain authoritative.
cp Tools/MangaRuntime/test-support/pinned-apks/*.apk "$fixture_dir/"
python3 - "$fixture_dir" <<'PY'
import hashlib, pathlib, sys
root = pathlib.Path(sys.argv[1])
expected = {
    'tachiyomi-en.onemangaco-v1.6.41.apk': '483f50f8f39f33aacd2c4e4eb081f2a744dfdfaf6de2a618c729e7cdec3db1dc',
    'tachiyomi-en.schalescans-v1.6.1.apk': '4763c5dba13c71e84915906bf2f65194b0e80cadd5ea1a05bc7015ca1ecc012f',
    'tachiyomi-all.toonlook-v1.6.2.apk': 'be1435cbf69b5feac654328583472629b07376de91ccbec3afa49ac9a8c86c7b',
    'tachiyomi-en.toonz-v1.6.8.apk': 'ae84ef4709700c93405fe94b780e52f84d8400ffd674ca3f0072d8123010b600',
    'tachiyomi-en.thedrawplay-v1.6.0.apk': '31d313fd1af048c2ee2d35d084ec51c38731ffdb87571be93211b049e8fb563d',
    'tachiyomi-en.omegascans-v1.6.53.apk': '4f1162c84020f7f292ac3d713a7afbaab6f3de876bcda89d9ab14e58dfd1c927',
    'tachiyomi-en.toonily-v1.6.81.apk': 'a953f158f254749db710d95e9827afb359d458c60c91e992669c3ee95c4ce1ed',
    'tachiyomi-all.mangaball-v1.6.8.apk': '469684289efc454669060b5a0f6034b0a43a3de4a8915a6a3a5bb1a00dff021c',
    'tachiyomi-all.mangafire-v1.6.41.apk': '4d98fe5f49f03375c578c107aae4055b3b58f691a4e3de9fa5930f9b8344f808',
    'tachiyomi-all.mangafire-v1.6.44.apk': '6f96ced4eba7bb86103c9720d926d55f4030bd9e50032ae6534f321df065759e',
    'tachiyomi-all.mangafire-v1.6.45.apk': '1713917ff8b0e766e228bbe6cdfa30be386dee2939083a3a482b902425d7ee7a',
    'tachiyomi-en.templescan-v1.6.73.apk': '4c6837b625d1ef72d8c8e771d04e7219d12fa693eba92b0a1120288207a86c7c',
    'tachiyomi-en.crunchyrollmanga-v1.6.0.apk': '188c6f80f9c013fa5aeba338dd4928645aa1b02067863a1a9de7a08327e00b19',
    'tachiyomi-es.catharsisworld-v1.6.15.apk': 'e7596641f61b63fa6c5ead619ed52402b7a818adb0312de366f41cff7da6f90b',
    'tachiyomi-es.templescanesp-v1.6.83.apk': '11596e79d38961d6bbd47d03c789999ef01f36dd6e878ce71023592d77e62224',
    'tachiyomi-pt.sakuramangas-v1.6.6.apk': '5e8e785471ff5d266560d3ffc94876f7c31f5095f338385cbd720b918416d88b',
    'tachiyomi-ru.rutoki-v1.6.0.apk': 'aff8a08f690ed1850c874a598de79ec5b034a60e7493a1ea9066683c7da7abf0',
    'tachiyomi-ru.webofcomics-v1.6.0.apk': '555b534e10954c58d420c2828472de790bbacb19bd6b2b65515348cac1665d39',
    'tachiyomi-en.infinityscans-v1.6.18.apk': '3229e46b59ffeb45663c94ddf8c27917f85a0df86b2c2c64891427a5aedd6200',
    'tachiyomi-en.mangakatana-v1.6.2.apk': '6e468060bdc3e67fe7408541d3a9b865a281192cbd1a1701042783cc86e1a979',
    'tachiyomi-es.submanhwa-v1.6.5.apk': '38090a9f5ca3f5ac7a1c1d8b371726bf430d7791d37f31f525095517a73b6ee9',
    'tachiyomi-en.mangakakalot-v1.6.32.apk': 'a87bc6775b2d3b009cc4f53a2cbea238484e602bd34d4c7f39400e7cffc99d9f',
    'tachiyomi-ru.senkuro-v1.6.2.apk': 'e20d6ec92fe63d847dcac742f4e5c421c45093c667f436195d33ee2b624f5a3e',
    'tachiyomi-ru.senkognito-v1.6.2.apk': 'e884b157f0fefdc582f4a10f48ae341c80dd054b37220076970d899f233b955f',
    'tachiyomi-en.mangapill-v1.4.9.apk': 'a89cedebe600d4545625b59022b4f241d8416c245916cb451476aaa954451b5c',
    'tachiyomi-en.mangapill-v1.6.1.apk': 'b94626f89395340eafb0a30092bfb5bd188736704860c5e8e211d33dfc0f80ec',
    'tachiyomi-vi.cuutruyenmoe-v1.6.4.apk': 'd4e91b8afab8d47801bc66c4758319c768c018b59d9caa75d8d9c63122f6dcdb',
    'tachiyomi-all.akuma-v1.4.10.apk': '9f5e744ee3066ccf0c785dc8f427af8b7854933997eee1fe349fea388d4ba39a',
    'tachiyomi-all.akuma-v1.6.11.apk': '42eb58229fdd014ba9fdce2da32213e371eba57a085bc24e935464cb76eebb06',
    'tachiyomi-all.commitstrip-v1.6.1.apk': '1d2267accb8fbda682ad2ca72a09d589a1436522445b59acc6f970722e39c920',
    'tachiyomi-en.weebcentral-v1.6.27.apk': 'ae35bbc00e513b7b673524ad002a8e2b5a4a60574cf6d7520c472565efdea545',
    'tachiyomi-all.mangaplus-v1.6.69.apk': '20977332afbd222ddd456cca3f818c218eda3108d3d0bf79b1c9f046cd33f705',
    'tachiyomi-all.mangadex-v1.6.6.apk': '427a5fda2eee84abec39fbe47ea4b7056dfa1ead7dad51bca55a30d905038d86',
    'tachiyomi-en.asurascans-v1.6.72.apk': 'e3218847b467ff19b4b4909000c1b11b9f60b761739fc9d2cd9df78ba2d5ad5c',
    'tachiyomi-en.comix-v1.6.54.apk': '6053794beb3416e8bb04fd0f523c8a0dede2aa4543422f45ad41a7526324fd6e',
    'tachiyomi-en.comix-v1.6.71.apk': '0c3bddc0047e2846bfd31cd92a9acc1e2408ce09a779ba484ebab39520201c2f',
    'tachiyomi-en.mangacloud-v1.6.2.apk': '5406bcc989521ce59e23ff7136055688a6c861439158e01b267e5f827fe9987e',
    'tachiyomi-en.manhuaus-v1.6.67.apk': 'fc2bf10804bedb7fa91afbd776253485975acb0058cbf3861d2a6c111c6124ed',
    'tachiyomi-all.cubari-v1.6.3.apk': 'a3d16c8ab63bd4bf5b77bdb131ca3a4dd6763181eb2dc5270f71ed9edcfc815b',
    'tachiyomi-all.mangaup-v1.6.4.apk': 'a280e64647f90b51026a0e3f12fca97af485a9184084913476b83ed40938f404',
    'tachiyomi-en.hiperdex-v1.6.92.apk': 'c269291eed0ae8350349b519cf3e62c717501c9bf8b1dda6b6a11970a3fc8146',
    'tachiyomi-all.namicomi-v1.6.3.apk': 'f00529283b4d6d5f19b0b2ce3aa0372cc74e1c4e2e57405e6bca3274af524ffe',
    'tachiyomi-all.comicfury-v1.6.1.apk': '61352659b17b08761468a6535cc7b888a7c8fc62b33d51b3c3e4f7891b687966',
    'tachiyomi-all.comicskingdom-v1.6.1.apk': '7c890adbb7a0e70332515d929f8fdbd117b8888e51685455ce135af7fda3a291',
    'tachiyomi-all.projectsuki-v1.6.2.apk': 'a1f140cf029bacdba0ca1fb1df12a74a02cc8747d6085943e2191833b88b4850',
    'tachiyomi-en.mangabuddy-v1.6.41.apk': '8fb9085776ad39aba949399461fd37e18f161d926a9a73b9d7dfb4e543d120a1',
    'tachiyomi-en.hentainexus-v1.6.22.apk': 'ed549c26694e0a789344134c6800ce9b73e8cd182162c0d066734a386b03a6d7',
    'tachiyomi-en.flamecomics-v1.6.3.apk': 'da82d151cb2e02bb39883382c2ed5c3539268a7c00e318d069d029c0a85d0f89',
    'tachiyomi-en.allanime-v1.6.32.apk': '33a6bbced5f34d7f455624ed20914894f32951f820808ce83304a2e41b39423d',
    'tachiyomi-en.deathtollscans-v1.6.7.apk': '91e908585cb5dfcc6942ef48d75da0dfabefe8f5a572fa886dd36efce863a9ec',
    'tachiyomi-en.dynasty-v1.6.3.apk': 'ea63dd11150330b62345aed42e3294d0dd04137e4ba74076180edd92b62c2742',
    'tachiyomi-en.hiveworks-v1.6.4.apk': 'a37bdeaaae251e274213ab9d32e4fcb19edbc79a9bdd4ddc14bd544e25678e99',
    'tachiyomi-fr.furyosquad-v1.6.1.apk': '055c253c61f2b40f7a782146b9496bfc7dce2df5ab6ef0c0ec13032e1c3867c7',
    'tachiyomi-en.mangafoxfun-v1.6.41.apk': '02f29619c96a828ff5c808d7272e963893dc3263c02cb17f88b812cf42e84cc8',
    'tachiyomi-en.assortedscans-v1.6.2.apk': '401a42c940352505ce3902d5fb5dbf1e9c0f9b1c18bd15a698df937561b0d6f0',
    'tachiyomi-en.digitalcomicmuseum-v1.6.1.apk': '9f2dc244f5dbb9e3e1562088f51ee9237d73f7c53babdbf1ea8339644d4365cb',
    'tachiyomi-ja.rawkuma-v1.6.44.apk': '4a0e926a51e4a63372914d055b0706cbfdd0070475c5881c00bdf1033e8a0dac',
    'tachiyomi-zh.manhuawu-v1.6.4.apk': '1f87f1520e9e186409177546fff5b4033b10c8185caf3b221fa79628f3d08694',
    'tachiyomi-all.lanraragi-v1.6.3.apk': 'f6f8c8d4e1982962b93a1840f1259a8bd300108df072e9d1e55ef6ee1fc6496d',
    'tachiyomi-all.mango-v1.6.1.apk': 'b8d4b4c5ff656cec74a44fcbe1bffc03c2beb2074ed5a9f75a18b92c03ab45b7',
    'tachiyomi-all.stashapp-v1.6.2.apk': '0a6392088c82d0cf89b5bf05e46f5bf665ef16b82909ec81882bd74672542b93',
    'tachiyomi-en.mangadotnet-v1.6.32.apk': 'ed7c588f4a97222d2f93c17f32ee31d4d9c732c9fc5083ca32e4930b620f7b92',
    'tachiyomi-zh.favcomic-v1.6.4.apk': '5b582b534d6f37850480d4ab0b74013b7020415337fff155f4fe1a0bf946933e',
    'tachiyomi-zh.noyacg-v1.6.8.apk': '26dc5422709b3485973bdc94fe3788838cf7c0be7a44fd3c78d28de67a17d94f',
    'tachiyomi-all.komga-v1.6.76.apk': 'dede0bffee741e570b0a6d781b094b10b3a49bafd366aa86937759296708c606',
    'tachiyomi-zh.jinmantiantang-v1.6.66.apk': '1417074dcc4eb6e20c4e2a96aa13ddacfb2478774edf3714bff477d6c3afb047',
    'tachiyomi-all.tappytoon-v1.6.4.apk': 'd56494a8c1cb2a6638bedf93f77d6e6045deadc07848b4b3ad7a4bf1df8f2041',
    'tachiyomi-ar.arabmanhwa-v1.6.58.apk': 'f71a7bcd711fecbbbb85410e3c1b967355395fac1b738ac4fc7faf1dce185ec8',
    'tachiyomi-ar.procomic-v1.6.12.apk': 'f74b3c7a20630a75bd1d2f01603e02bc6b53f6b3e2a2ec38f8735d6afccbacf5',
    'tachiyomi-es.codearc-v1.6.4.apk': '8966b1e4c061bb290359130fc086aeeffd53d82f226468804961d508f34225a0',
    'tachiyomi-es.inmanga-v1.6.3.apk': '9db7aef66cc10cb094be4fc2544aed802f6de8b8a6cc5c7ce5493aa76a81e1b6',
    'tachiyomi-es.lectorjpg-v1.6.51.apk': '811f74328e78f7c0d444289db01015d037bf6c925a3074c18cdaa4f09a4cf93e',
    'tachiyomi-ja.linemanga-v1.6.2.apk': 'd32044470fe7d9acbe42e23419cc4ffe7b0a2e73a3cea7f9943ad491f58a8cd6',
    'tachiyomi-ru.nudemoon-v1.6.33.apk': 'c9aca395b50a8ea00291ae07a45c325b3a7faeb090f21de124dc46d3762dc162',
    'tachiyomi-all.danbooru-v1.6.2.apk': 'c1ae1a7c6dec837357b20e5696f5141499a7bcb8fe77177231000efbc238f371',
    'tachiyomi-all.hentaifox-v1.6.22.apk': 'a1a99b109e5e4dc3e01b38ddd0a685a9940e3e7cf21239ba577c2d1bb41dd256',
    'tachiyomi-all.pixiv-v1.6.1.apk': 'ebaca0bcfeddeafe56ec7b7beb13f9a02ec495bcfb34927d5cd9fcdbf13b27da',
    'tachiyomi-all.webcomics-v1.6.14.apk': '2e1adc1d48ca48cc051c6cd7c21565ebee9f362d4fc6b6086e9e275e3b7f0e6a',
    'tachiyomi-en.hentaihere-v1.6.2.apk': '7c2a8d16f8bf64204968c015be8432b9835fa1357dc6d53b39d19e03cb38a8e6',
    'tachiyomi-ko.sbxh-v1.6.2.apk': '0d0ea79662866799ff61f55e360b33f0f1a20ec6b064614d204ab38e38ab1069',
    'tachiyomi-pt.nexusmangas-v1.6.4.apk': 'fa417ed5258faf82b723e801f960729402181a47f33d9d2ea98f8ba93df14300',
    'tachiyomi-ru.wamanga-v1.6.3.apk': '82c71181f8f9cb82d617d486fcb3d117d8080e8274d6d735f1135bc898e0a441',
    'tachiyomi-zh.comicabc-v1.6.2.apk': '566c2e9b7f5f4b4f65e7d7e0a8584f9c9a82616ab2c4e0bdd7bb2f87342e685c',
    'tachiyomi-es.lectormonline-v1.6.6.apk': 'ff3c6e7d0b1d6a3195646512b256ada0006959398b861c2f4e4dbf8b7021b525',
    'tachiyomi-all.peppercarrot-v1.6.1.apk': 'dbb6250988414e079a74482925bbd9855cc9ca62f6d1c6f0ee921b083e276368',
    'tachiyomi-en.infinitescan-v1.6.1.apk': 'b83d7efa4bed2a4538ff518ba3e3d2bbad27810ae92d4da956d6ada6fb594e5d',
    'tachiyomi-en.leslievictims-v1.6.1.apk': '65d789e06e218bdcb64e9685fa95493abadfa848e1e2688bbe8ce08c2aea1adf',
    'tachiyomi-en.dcuniverseinfinite-v1.6.2.apk': 'a153e7a30ffd79b2359bf8d9f0138ac3c7ca5fefda390f407921ed580cffb10a',
}
for name, digest in expected.items():
    assert hashlib.sha256((root / name).read_bytes()).hexdigest() == digest, name
PY
python3 -c 'import hashlib; from pathlib import Path; assert hashlib.sha256(Path("Tools/MangaRuntime/test-support/shared-jvm-probe.dex").read_bytes()).hexdigest() == "11bc678a705469c525b3bdff11aedd045cf09894a15cb9ed994ec697f714d3db"'
# The app builds only need the checked fixtures; the tests run in their own job.
if [[ "${1:-}" == --fixtures-only ]]; then exit 0; fi
MANGA_TEST_APK_DIR="$fixture_dir" cargo test --locked --manifest-path Tools/MangaRuntime/Cargo.toml -j 2
