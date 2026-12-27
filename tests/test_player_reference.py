"""Dependency-free contracts for offline player references and their entry points."""
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET


# --- clone-first copies: APFS clones on macOS, plain shutil elsewhere (rule: "Reference inputs; clone, never copy") ---
import shutil as _cc_shutil


def _cc_build():
    import ctypes
    import os
    import sys

    names = ('copyfile', 'copy', 'copy2', 'copytree')
    orig = {n: getattr(_cc_shutil, n) for n in names}
    clonefile = None
    if sys.platform == 'darwin':
        try:
            clonefile = ctypes.CDLL(None, use_errno=True).clonefile
            clonefile.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32)
            clonefile.restype = ctypes.c_int
        except (OSError, AttributeError):
            clonefile = None
    umask = os.umask(0)
    os.umask(umask)

    def clone(name, src, dst, follow):
        # Clone only when shutil is unpatched, src is a regular file and dst does not exist yet; else plain shutil.
        if clonefile is None or any(getattr(_cc_shutil, n) is not orig[n] for n in names):
            return False  # a test has patched shutil: let the patched function handle it
        if os.path.lexists(dst) or not (os.path.isfile(src) and (follow or not os.path.islink(src))):
            return False
        if clonefile(os.fsencode(src), os.fsencode(dst), 0 if follow else 1) != 0:
            return False
        os.chflags(dst, 0, follow_symlinks=False)  # clones inherit the source's flags (e.g. uchg)
        if name == 'copy2':
            _cc_shutil.copystat(src, dst, follow_symlinks=follow)
        else:
            if name == 'copy':
                _cc_shutil.copymode(src, dst, follow_symlinks=follow)
            else:
                os.chmod(dst, 0o666 & ~umask)
            os.utime(dst, None)
        return True

    def copyfile(src, dst, *, follow_symlinks=True):
        if clone('copyfile', src, dst, follow_symlinks):
            return dst
        return getattr(_cc_shutil, 'copyfile')(src, dst, follow_symlinks=follow_symlinks)

    def make(name):
        def copier(src, dst, *, follow_symlinks=True):
            target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
            if clone(name, src, target, follow_symlinks):
                return target
            return getattr(_cc_shutil, name)(src, dst, follow_symlinks=follow_symlinks)
        return copier

    copy, copy2 = make('copy'), make('copy2')
    mapped = {orig['copy2']: copy2, orig['copy']: copy, orig['copyfile']: copyfile}

    def copytree(src, dst, *args, **kwargs):
        patched = any(getattr(_cc_shutil, n) is not orig[n] for n in names)
        if len(args) < 3 and not patched:  # copy_function not passed positionally; shutil not patched by a test
            fn = kwargs.get('copy_function', orig['copy2'])
            kwargs['copy_function'] = mapped.get(fn, fn)
        return getattr(_cc_shutil, 'copytree')(src, dst, *args, **kwargs)

    return copyfile, copy, copy2, copytree


_cc_copyfile, _cc_copy, _cc_copy2, _cc_copytree = _cc_build()
# --- end clone-first copies ---


ROOT = Path(__file__).resolve().parents[1]
REF = ROOT / 'docs/player-reference'
DATA = json.loads((REF / 'manual-content.json').read_text())
ALLOW = json.loads((ROOT / 'tools/package/allowlist.json').read_text())


class Links(HTMLParser):
    def __init__(self, text):
        super().__init__()
        self.links = []
        self.feed(text)
    def handle_starttag(self, tag, attrs):
        self.links.extend(value for key, value in attrs if key in ('href', 'src') and value)


class PlayerReference(unittest.TestCase):
    def test_remaster_reference_tracks_current_modes_and_browser_shortcuts(self):
        source=(ROOT/'tools/build_player_reference.py').read_text()
        for name in ['EGA Upscaled', 'Genesis Upscaled', 'Modern', 'Tactical', 'HUD Style', 'Restore full-quality defaults']:
            self.assertIn(name,source)
        self.assertIn('Windows, Linux and the browser use Control + Alt',source)
        for row in DATA['remaster_controls'][:4]:self.assertIn('browser use Ctrl+Alt',row['description'])

    def test_manual_inventory_and_source_fingerprint(self):
        self.assertEqual(len(DATA['missions']), 8)
        self.assertEqual(len(DATA['vehicles']), 16)
        self.assertEqual(len(DATA['keyboard_controls']), 35)
        self.assertEqual(len(DATA['anti_tank_guided_weapons']), 5)
        self.assertEqual(len(DATA['ammunition_and_armament']), 6)
        self.assertEqual(len(DATA['stations']), 5)
        self.assertEqual(DATA['source']['sha256'], '4545710cf18793fe03f4147808a58db4cae72b62e96bb28cd791db661934b618')
        for section in ['missions', 'vehicles', 'keyboard_controls', 'stations', 'anti_tank_guided_weapons', 'ammunition_and_armament', 'other_units_and_objectives']:
            for row in DATA[section]:
                self.assertTrue(row['page_refs'], row['name'])
                for page in row['page_refs']:
                    self.assertEqual(page['pdf_page_1_based'], page['printed_page'] + 4)
        self.assertNotIn(DATA['source']['path'], ALLOW['source'] + ALLOW['private'])

    def test_friendly_units_and_uncertain_fst_values_preserved(self):
        self.assertEqual({v['name'] for v in DATA['vehicles'] if v['allegiance']=='FRIENDLY'}, {'M113', 'M1A1 Abrams', 'M2 Bradley', 'M60A3'})
        fst = next(v for v in DATA['vehicles'] if v['name']=='FST-1')
        self.assertIsNone(fst['specs']['combat_weight_tons'])
        self.assertIsNone(fst['specs']['maximum_speed_kmh'])
        self.assertIn('rumors', fst['description'].lower())
        m60 = next(v for v in DATA['vehicles'] if v['name']=='M60A3')
        self.assertEqual(m60['specs']['range_m'], 750)

    def test_original_creators_are_prominent_and_source_bound(self):
        credits=json.loads((REF/'credits.json').read_text())
        self.assertEqual(credits['studio'],'Dynamix')
        self.assertEqual(credits['publisher'],'Electronic Arts')
        self.assertEqual(credits['source']['sha256'],'97b431e019a277f63239da90ddebd27c02a2417a2d7dfa750e94fc6faf7a07ae')
        names={n for r in credits['rows'] for n in r['names']}
        self.assertEqual(names,{'Damon Slye','David McClurg','Richard Rayl','Greg Volkmer','Kobi Miller','Cyrus Kanga','Jerry Luttrell','Rich Hilleman'})
        readme=(ROOT/'README.md').read_text()
        self.assertLess(readme.index('## Original creators'),readme.index('## Artwork'))
        for n in names:self.assertIn(n,readme)
        for file in ['keyboard-controls.html','field-guide.html']:
            if not (REF/file).exists():continue
            text=(REF/file).read_text()
            self.assertIn('Original creators',text)
            for n in names:self.assertIn(n,text)

    def test_visual_inventory_and_provenance(self):
        visuals=json.loads((REF/'visuals.json').read_text())
        self.assertEqual({r['name'] for r in visuals['maps']},{r['name'] for r in DATA['missions']})
        self.assertEqual({r['name'] for r in visuals['manual_maps']},{r['name'] for r in DATA['missions']})
        self.assertEqual(len(visuals['wireframes']),16)
        self.assertEqual(len({r['file'] for r in visuals['wireframes'] if r['file']}),14)
        self.assertIsNone(next(r['file'] for r in visuals['wireframes'] if r['name']=='FST-1'))
        self.assertEqual(next(r['file'] for r in visuals['wireframes'] if r['name']=='BRDM-3'),'wireframe-brdm-2.png')
        for group in visuals.values():
            for r in group:
                if not r['file']:continue
                self.assertEqual(Path(r['file']).name,r['file'])
                self.assertIn('docs/player-reference/'+r['file'],ALLOW['private'])
                if r.get('native_file'):
                    self.assertEqual(Path(r['native_file']).name,r['native_file'])
                    self.assertIn('docs/player-reference/'+r['native_file'],ALLOW['private'])
        for file,rows,hash_key in [('maps-provenance.json','maps','svg_sha256'),('manual-maps-provenance.json','maps','output_sha256'),('wireframes-provenance.json','drawings','output_sha256')]:
            prov=json.loads((REF/file).read_text())
            for r in prov[rows]:
                path=REF/r['file']
                if path.exists():self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(),r[hash_key])
                if r.get('native_file'):
                    native=REF/r['native_file']
                    if native.exists():
                        raw=native.read_bytes()
                        self.assertEqual(raw[:8],b'\x89PNG\r\n\x1a\n')
                        self.assertEqual(int.from_bytes(raw[16:20],'big'),2400)
                        self.assertEqual(hashlib.sha256(raw).hexdigest(),r['native_png_sha256'])
        mapping=json.loads((REF/'maps-provenance.json').read_text())['mapping']
        self.assertEqual(len(mapping['instruction_slices']),9)
        self.assertEqual(mapping['original_titles'][0],'NUREMBURG HIGHWAY')

    @unittest.skipUnless((REF/'scenario-convoy.svg').exists(), 'Generated private assets are outside the source-only kit')
    def test_terrain_maps_show_static_structures_and_fit_their_terrain(self):
        # Convoy and Siegen share terrain; only their bridges, buildings and
        # one tree differ. Omitting structures made the two maps identical.
        # Mass Destruction occupies 29 of 48 rows and must not sit half empty.
        rows={r['name']:r for r in json.loads((REF/'maps-provenance.json').read_text())['maps']}
        self.assertEqual(len(rows),8)
        for name,row in rows.items():
            self.assertGreaterEqual(row['features']['bridge'],1,name)
            self.assertGreaterEqual(row['features']['building'],1,name)
            x,y,w,h=row['frame_cells']
            self.assertTrue(x>=0 and y>=0 and 0<w<=49 and 0<h<=49,name)
        self.assertEqual(rows['Mass Destruction']['frame_cells'],[7,0,40,29])
        convoy,siegen=((REF/rows[n]['file']).read_text() for n in ('Convoy','Siegen Infiltration'))
        strip=lambda text:text[text.index('</title>'):]
        self.assertNotEqual(strip(convoy),strip(siegen))
        source=(ROOT/'tools/build_reference_maps.py').read_text()
        self.assertNotIn('extent=50*4096',source)
        for label in ['Bridge','Building','Trees']:self.assertIn(f"'{label}'",source)

    def test_contextual_controls_are_distinct(self):
        zoom = [r for r in DATA['keyboard_controls'] if r['name']=='Z']
        self.assertEqual({tuple(r['stations']) for r in zoom}, {('gunner',), ('commander',)})
        self.assertEqual(len([r for r in DATA['keyboard_controls'] if r['name']=='Enter']), 3)
        self.assertEqual({r['name'] for r in DATA['keyboard_controls'] if r['name'].startswith('F')}, {'F1','F2','F3','F4','F5','F7','F8','F9','F10'})
        text = (ROOT/'tools/build_player_reference.py').read_text()
        for chord in ['Cmd+S','Cmd+L','Cmd+Shift+L','Cmd+G','Ctrl+Alt+S','Ctrl+Alt+L','Ctrl+Alt+Shift+L','Ctrl+Alt+G']:
            self.assertIn(chord, text)
        self.assertIn("('Toggle 8x / normal speed','Tab','Tab')",text)
        self.assertEqual(len([r for r in DATA['remaster_controls'] if r['name']=='Tab']),1)

    def test_mosel_defense_uses_the_approved_restoration(self):
        visuals=json.loads((REF/'visuals.json').read_text())
        row=next(r for r in visuals['manual_maps'] if r['name']=='The Mosel Defense')
        self.assertEqual(row['file'],'manual-map-the-mosel-defense.png')
        self.assertEqual(row['caption'],'Remastered manual map')
        provenance=json.loads((REF/'manual-maps-provenance.json').read_text())
        restored=next(r for r in provenance['maps'] if r['name']=='the-mosel-defense')
        expected='b34c2014c62ad70e582b5e88b5c42768306b35acbfc3164ecad41b0338373221'
        self.assertEqual(restored['restoration_source'],'website/artwork/maps/the-mosel-defense-nato.png')
        self.assertEqual(restored['previous_restoration_sha256'],'6a4b5d33e17802515179adfa74b6f947ff2a89729bd469e5d1593bb21a907427')
        self.assertEqual(restored['output_sha256'],expected)
        self.assertEqual(restored['restoration_source_sha256'],expected)
        self.assertEqual(restored['source_crop_sha256'],'aa85012ec5c429d89369aa54ff0fbbb4c5f249b35360c8a49d6316079a8fb9a2')
        path=REF/row['file']
        if path.exists():
            raw=path.read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(),expected)
            self.assertEqual((int.from_bytes(raw[16:20],'big'),int.from_bytes(raw[20:24],'big')),(1254,1254))
        terrain=next(r for r in visuals['maps'] if r['name']=='The Mosel Defense')
        self.assertEqual(terrain['file'],'scenario-the-mosel-defense.svg')
        html=REF/'field-guide.html'
        if html.exists():
            self.assertIn('alt="The Mosel Defense: Remastered manual map"',html.read_text())

    def test_interface_capture_flushes_the_owned_viewport(self):
        fixture=(ROOT/'godot/tests/test_pc_interface_reference.gd').read_text()
        self.assertNotIn('await RenderingServer.frame_post_draw',fixture)
        self.assertIn('RenderingServer.force_draw(false)',fixture)
        self.assertIn('RenderingServer.force_sync()',fixture)
        self.assertIn('create_timer(60)',fixture)
        self.assertEqual(fixture.count('await rendered_frame()'),5)
        self.assertIn('"complete scenario map screenshot: "+scenario',fixture)
        self.assertIn('child.get_child(0).text==scenario',fixture)

    def test_gate_runs_interface_reference_and_requires_receipts(self):
        gate=(ROOT/'tools/validate.sh').read_text()
        self.assertIn('run_check pc_interface_reference ./tools/godot.sh --headless --script res://tests/test_pc_interface_reference.gd',gate)
        for receipt in ["'^PC_INTERFACE_REFERENCE: [1-9][0-9]* checks, 0 errors$'","'^RUNTIME_SMOKE_PASS:'","'^SIMULATION: [1-9][0-9]* checks passed$'","'^PC_GRAPHICS_MODES: PASS; [1-9][0-9]* checks;'"]:
            self.assertIn(receipt,gate)
        self.assertIn('run_check runtime ./tools/godot.sh --headless --verbose -- --smoke-test',gate)
        self.assertIn('pc_portrait_art|',gate)
        smoke=(ROOT/'godot/scripts/main.gd').read_text().split('func _smoke_test()',1)[1]
        self.assertNotIn('assert(',smoke)
        self.assertIn('print("RUNTIME_SMOKE_PASS:',smoke)

    def test_godot_fixtures_fail_instead_of_hanging(self):
        draw=(ROOT/'godot/tests/test_pc_draw_pass.gd').read_text()
        self.assertNotIn('await RenderingServer.frame_post_draw',draw)
        self.assertIn('RenderingServer.force_draw(false)',draw)
        self.assertIn('RenderingServer.force_sync()',draw)
        self.assertIn('native capture requires a windowed run',draw)
        for name,deadline in [('test_pc_draw_pass','create_timer(120)'),('test_pc_plate_art','create_timer(180)'),('test_pc_portrait_art','create_timer(180)'),('test_pc_newspaper_art','create_timer(90)'),('test_simulation','create_timer(60)')]:
            self.assertIn(deadline,(ROOT/f'godot/tests/{name}.gd').read_text(),name)
        self.assertIn('_run.call_deferred()',(ROOT/'godot/tests/test_simulation.gd').read_text())
        modes=(ROOT/'godot/tests/test_pc_graphics_modes.gd').read_text()
        self.assertNotIn('var report:Dictionary=JSON.parse_string',modes)
        self.assertNotIn(')[0]',modes)
        plate=(ROOT/'godot/tests/test_pc_plate_art.gd').read_text()
        self.assertNotIn('args[args.find(',plate)
        for flag in ['--fixture','--art','--output']:self.assertIn(f'arg_value(args,"{flag}")',plate)
        news=(ROOT/'godot/tests/test_pc_newspaper_art.gd').read_text()
        self.assertIn('artifacts/pc-newspapers-native',news)
        self.assertNotIn('output=args[args.find("--output")+1]',news)
        reticle=(ROOT/'godot/tests/test_pc_reticle_target.gd').read_text()
        for fault in ['"ink_color"','"ink_color_white"','pixel_sha256=digest(data[0].get_region(Reticle.TARGET_BOX))']:self.assertIn(fault,reticle)

    def test_all_scenario_maps_use_matching_colour_restorations(self):
        visuals=json.loads((REF/'visuals.json').read_text())
        provenance=json.loads((REF/'manual-maps-provenance.json').read_text())
        by_file={r['file']:r for r in provenance['maps']}
        style='6a4b5d33e17802515179adfa74b6f947ff2a89729bd469e5d1593bb21a907427'
        self.assertEqual(len(visuals['manual_maps']),8)
        for row in visuals['manual_maps']:
            self.assertEqual(row['caption'],'Remastered manual map')
            source=by_file[row['file']]
            self.assertEqual(source['restoration_source_sha256'],source['output_sha256'])
            self.assertNotEqual(source['source_crop_sha256'],source['output_sha256'])
            self.assertEqual(source.get('style_reference_sha256',style),style)
            path=REF/row['file']
            if path.exists():
                raw=path.read_bytes()
                self.assertEqual(hashlib.sha256(raw).hexdigest(),source['output_sha256'])
                self.assertEqual((int.from_bytes(raw[16:20],'big'),int.from_bytes(raw[20:24],'big')),(1254,1254))
        html=REF/'field-guide.html'
        if html.exists():
            text=html.read_text()
            for row in visuals['manual_maps']:
                self.assertIn(f'alt="{row["name"]}: Remastered manual map"',text)

    def test_field_guide_only_authoring_preserves_controls_and_models(self):
        source=(ROOT/'tools/build_player_reference.py').read_text()
        self.assertIn("parser.add_argument('--field-guide-only'",source)
        self.assertIn('if args.field_guide_only:',source)
        self.assertIn("outputs=['field-guide.pdf'] if args.field_guide_only",source)
        # Kept SVG studies and the PDF studies must come from the same catalogue.
        branch=source.split('if args.field_guide_only:',1)[1].split('else:',1)[0]
        self.assertIn("get('catalog_sha256')",branch)
        self.assertIn('SystemExit',branch)
        # Preflight fails before any renderer runs; every renderer stages, and only stage_commit writes REF.
        main=source.split('def main():',1)[1]
        for render in ["staged[REF/'keyboard-controls.html']","staged[REF/'field-guide.html']",'illustrations(data,staged)','keyboard_pdf(data)','field_pdf(data']:
            self.assertLess(main.index('Native terrain map PNG missing'),main.index(render),render)
            self.assertLess(main.index('if args.render_maps:native_maps(staged)'),main.index(render),render)
            self.assertLess(main.index(render),main.index('stage_commit(staged)'),render)
        for write in ('.write_text(','.write_bytes(','copyfile('):self.assertNotIn(write,main.split('stage_commit(staged)')[0])

    @unittest.skipUnless((ROOT/'local-art/pc-modern/catalog.json').exists() and (REF/'illustrations.json').exists(), 'Private Modern catalogue is outside the source-only kit')
    def test_model_studies_match_the_current_modern_catalogue(self):
        built=json.loads((REF/'illustrations.json').read_text())['catalog_sha256']
        self.assertEqual(built,hashlib.sha256((ROOT/'local-art/pc-modern/catalog.json').read_bytes()).hexdigest())

    @unittest.skipUnless((REF/'field-guide.html').exists(), 'Generated private assets are outside the source-only kit')
    def test_scenario_html_pairs_the_two_maps(self):
        text=(REF/'field-guide.html').read_text()
        self.assertEqual(text.count('<div class="scenario-map-pair">'),8)
        pairs=text.split('<div class="scenario-map-pair">')[1:]
        for mission,pair in zip(DATA['missions'],pairs):
            markup=pair.split('</div>',1)[0]
            self.assertIn('manual-map-',markup)
            self.assertIn('scenario-',markup)
            self.assertEqual(markup.count('<figure '),2)
            self.assertIn(mission['name'],markup)
        # Paired figures fill equal grid columns; the standalone map rule's auto
        # margins would shrink each to its image's intrinsic width.
        css=text.split('<style>',1)[1].split('</style>',1)[0]
        self.assertGreater(css.index('.scenario-map-pair figure.maps,.scenario-map-pair figure.manual_maps{max-width:none;margin:24px 0}'),css.index('figure.maps,figure.manual_maps{max-width:720px;margin:24px auto}'))

    @unittest.skipUnless((REF/'field-guide.pdf').exists(), 'Generated private assets are outside the source-only kit')
    def test_pdf_scenario_pairs_share_landscape_pages(self):
        try:
            from pypdf import PdfReader
        except ImportError:
            self.skipTest('PDF authoring dependency pypdf is unavailable')
        pages=PdfReader(REF/'field-guide.pdf').pages
        self.assertEqual(len(pages),31)
        headings=[page.extract_text().splitlines()[1] for page in pages]
        for index,mission in enumerate(DATA['missions']):
            pair=pages[2+index]
            self.assertGreater(pair.mediabox.width,pair.mediabox.height)
            text=' '.join(pair.extract_text().split())
            self.assertIn(mission['name'],text)
            self.assertIn('NATO-style manual map',text)
            self.assertIn('Extracted PC game-data map',text)
            for key in ['description','primary_objective','secondary_objective','restriction']:
                if mission.get(key):self.assertIn(mission[key],text)
            for hazard in mission.get('hazards',[]):self.assertIn(hazard,text)
            self.assertEqual(headings.count(mission['name']),1)
            # The NATO raster and extracted vector drawing occupy separate columns.
            images=[obj.get_object() for obj in pair['/Resources']['/XObject'].values()
                    if obj.get_object().get('/Subtype')=='/Image']
            self.assertEqual(len(images),1)
            self.assertIn(' re',pair.get_contents().get_data().decode('latin1'))
        self.assertTrue(all(page.mediabox.width<page.mediabox.height for page in pages[10:]))

    @unittest.skipUnless((REF/'field-guide.pdf').exists() and (REF/'keyboard-controls.pdf').exists(), 'Generated private assets are outside the source-only kit')
    def test_pdfs_are_branded_and_compact(self):
        try:
            from pypdf import PdfReader
        except ImportError:
            self.skipTest('PDF authoring dependency pypdf is unavailable')
        for name,title,count in [('field-guide.pdf','M1 Abrams Battle Tank Fan Remaster Field Guide: Scenarios & Vehicles',31),('keyboard-controls.pdf','M1 Abrams Battle Tank Fan Remaster: Keyboard Controls',3)]:
            reader=PdfReader(REF/name)
            self.assertEqual(len(reader.pages),count)
            self.assertEqual(reader.metadata.title,title)
            self.assertEqual(reader.metadata.creator,'Abrams Fan Remaster')
            self.assertIn('Dynamix',reader.metadata.subject)
            self.assertIn('fan remaster',reader.metadata.get('/Keywords',''))
        self.assertLessEqual((REF/'field-guide.pdf').stat().st_size,6_000_000)
        for page in PdfReader(REF/'field-guide.pdf').pages:
            for obj in (page['/Resources'].get('/XObject') or {}).values():
                image=obj.get_object()
                if image.get('/Subtype')=='/Image':self.assertEqual(list(image.get('/Filter')),['/DCTDecode'])

    @unittest.skipUnless((REF/'field-guide.html').exists(), 'Generated private assets are outside the source-only kit')
    def test_printed_html_is_light_and_shows_specifications(self):
        for name in ('field-guide.html','keyboard-controls.html'):
            text=(REF/name).read_text()
            # A dark colour-scheme painted print margins near-black.
            self.assertIn('@media print{:root{color-scheme:light}html{background:#fff}',text)
            self.assertIn('addEventListener("beforeprint"',text)
        css=(REF/'field-guide.html').read_text().split('@media print{',1)[1]
        self.assertIn('.grid{display:block}',css)
        self.assertNotIn('Modern model study.',(REF/'visuals.json').read_text())

    @unittest.skipUnless((REF/'field-guide.html').exists(), 'Generated private assets are outside the source-only kit')
    def test_ranges_read_as_spans_not_lists(self):
        html=(REF/'field-guide.html').read_text()
        self.assertNotIn('Range: [',html)
        for low,high in [(0,2500),(770,4000),(0,100)]:self.assertIn(f'Range: {low} to {high} m',html)
        try:
            from pypdf import PdfReader
        except ImportError:
            self.skipTest('PDF authoring dependency pypdf is unavailable')
        text=PdfReader(REF/'field-guide.pdf').pages[27].extract_text()
        self.assertNotIn('[',text)
        self.assertIn('770 to 4000 m',text)

    def test_reader_copy_is_concise_and_credit_is_fan_remastered(self):
        author=(ROOT/'tools/build_player_reference.py').read_text()
        native=(ROOT/'godot/scripts/pc_reference_library.gd').read_text()
        for source in [author,native,(ROOT/'tools/standalone/Launcher.swift').read_text(),(ROOT/'godot/scripts/portable_setup.gd').read_text()]:
            self.assertIn('Fan Remastered by Nell Watson',source)
        for text in [author,json.dumps(json.loads((REF/'visuals.json').read_text()))]:
            for phrase in ['BRDM-3 uses','supplies no','no illustration','as directed by the manual']:
                self.assertNotIn(phrase,text)

    def test_reviewed_static_assets_and_source_closure(self):
        for name in ['keyboard-controls.html','field-guide.html','keyboard-controls.pdf','field-guide.pdf']:
            path = 'docs/player-reference/' + name
            self.assertIn(path, ALLOW['private'])
            self.assertNotIn(path, ALLOW['source'])
        for name in ['godot/scripts/pc_interface_theme.gd','godot/scripts/pc_reference_library.gd','tools/build_reference_maps.py','tools/build_player_reference.py','tests/test_player_reference.py','godot/tests/test_pc_interface_reference.gd']:
            self.assertIn(name, ALLOW['source'])
        source_ci = (ROOT/'tools/package/source_ci.py').read_text()
        self.assertIn('tests.test_player_reference', source_ci)

    def test_local_reference_guards_and_no_new_game_accelerators(self):
        swift=(ROOT/'tools/standalone/Launcher.swift').read_text()
        self.assertIn('guard ["keyboard-controls.html", "field-guide.html"].contains(name)', swift)
        self.assertIn('fileExists(atPath: url.path)', swift)
        self.assertIn('openReference("keyboard-controls.html")', swift)
        theme=(ROOT/'godot/scripts/pc_interface_theme.gd').read_text()
        # The help reader maps names to tabs; only its manifest allowlist opens files.
        self.assertNotIn('reference_path', theme)
        library=(ROOT/'godot/scripts/pc_reference_library.gd').read_text()
        self.assertIn('if name not in ["manual-content.json","visuals.json","credits.json"]: return {}', library)
        self.assertIn('FileAccess.file_exists(path)', library)
        self.assertIn('show_reference(host: Window', theme)
        self.assertNotIn('OS.shell_open', theme)
        play=(ROOT/'godot/scripts/pc_play_menu.gd').read_text()
        help_section=play.split('help_popup=PopupMenu.new()', 1)[1].split('refresh_controls()',1)[0]
        self.assertIn('_watch(help_popup)', help_section)
        self.assertNotIn('Shortcut.new', help_section)
        self.assertNotIn('set_item_accelerator', help_section)

    def test_glass_has_accessibility_fallback_and_no_frame_shader(self):
        swift=(ROOT/'tools/standalone/Launcher.swift').read_text()
        self.assertIn('NSVisualEffectView', swift)
        self.assertIn('accessibilityDisplayShouldReduceTransparency', swift)
        self.assertIn('accessibilityDisplayOptionsDidChangeNotification', swift)
        theme=(ROOT/'godot/scripts/pc_interface_theme.gd').read_text()
        for forbidden in ['_process(', 'ShaderMaterial', 'hint_screen_texture', 'create_tween(']:
            self.assertNotIn(forbidden, theme)

    @unittest.skipUnless((REF/'field-guide.html').exists(), 'Generated private assets are outside the source-only kit')
    def test_html_asset_links_and_catalogue_coverage(self):
        for name in ['field-guide.html','keyboard-controls.html']:
            text=(REF/name).read_text()
            for target in Links(text).links:
                if target.startswith('#'):continue
                self.assertFalse('://' in target or target.startswith('/'), target)
                self.assertTrue((REF/target).is_file(), target)
                self.assertIn('docs/player-reference/'+target, ALLOW['private'])
            self.assertIn('default-src \'none\'', text)
            self.assertIn('prefers-reduced-transparency', text)
        catalogue=(REF/'field-guide.html').read_text()
        for section in ['missions','vehicles','anti_tank_guided_weapons','ammunition_and_armament','other_units_and_objectives','stations']:
            for row in DATA[section]:self.assertIn(row['name'], catalogue)
        # Every catalogue card takes part in search filtering and the match count.
        self.assertEqual(catalogue.count('<article data-search'),catalogue.count('<article'))
        controls=(REF/'keyboard-controls.html').read_text()
        self.assertIn('Menus and briefings', controls)
        self.assertIn('Radio and thermal', controls)

    @unittest.skipUnless((REF/'vehicle-m113.svg').exists(), 'Private model studies are outside the source-only kit')
    def test_sixteen_model_studies_are_named_valid_and_local(self):
        figures=json.loads((REF/'illustrations.json').read_text())['vehicles']
        self.assertEqual({r['name'] for r in figures}, {r['name'] for r in DATA['vehicles']})
        self.assertEqual(len(figures),16)
        for row in figures:
            svg=ET.fromstring((REF/row['svg']).read_text())
            self.assertIn(row['name'], svg.find('{http://www.w3.org/2000/svg}title').text)
            self.assertGreater(row['triangles'],0)
            self.assertEqual(len(row['model_sha256']),64)
            self.assertNotIn('script', (REF/row['svg']).read_text())


@unittest.skipUnless(__import__('importlib').util.find_spec('reportlab'), 'ReportLab is an authoring-only dependency')
class PlayerReferenceBuild(unittest.TestCase):
    def setUp(self):
        import tempfile
        from tools import build_player_reference as builder
        from reportlab.pdfbase import pdfmetrics
        from reportlab.pdfbase.ttfonts import TTFont
        pdfmetrics.registerFont(TTFont('Barlow', str(ROOT/'godot/assets/fonts/BarlowCondensed-SemiBold.ttf')))
        self.builder, tmp = builder, tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def test_model_studies_draw_exactly_back_to_front(self):
        # A part standing on a long floor: the floor's centroid is nearer the
        # viewer than the part's, so centroid sorting painted the floor over it.
        floor=((-400.,-400.,0.),(400.,-400.,0.),(0.,400.,0.))
        part=((-20.,300.,8.),(20.,300.,8.),(0.,300.,40.))
        self.assertGreater(sum(self.builder._dot(p,self.builder.STUDY_VIEW) for p in floor)/3,sum(self.builder._dot(p,self.builder.STUDY_VIEW) for p in part)/3)
        model={'shape_index':0,'triangles':[{'vertices':floor,'color':[90,110,70],'material':'paint'},{'vertices':part,'color':[200,40,30],'material':'paint'}],
               'source_lines':[{'vertices':[(0.,300.,-50.),(0.,300.,-10.)]}]}
        colours=[colour for _,colour in self.builder.model_polygons(model)]
        self.assertGreater(colours[-1][0],3*colours[-1][1])  # the lit red part
        # A line below the floor is drawn before (under) it.
        self.assertEqual(colours[0],(45,54,47))
        figures=json.loads((REF/'illustrations.json').read_text())['vehicles'] if (REF/'illustrations.json').exists() else []
        for row in figures:self.assertGreaterEqual(row['polygons'],row['triangles']+row['lines'])

    def test_unchanged_content_rebuilds_byte_identical_pdf(self):
        from unittest import mock
        digests = []
        for run in ('a', 'b'):
            (self.tmp/run).mkdir()
            with mock.patch.object(self.builder, 'PDF', self.tmp/run):
                self.builder.keyboard_pdf(DATA)
            raw = (self.tmp/run/'keyboard-controls.pdf').read_bytes()
            digests.append(hashlib.sha256(raw).hexdigest())
        self.assertEqual(digests[0], digests[1])
        self.assertIn(b"/CreationDate (D:20000101000000+00'00')", raw)

    def test_failed_render_leaves_the_tracked_set_untouched(self):
        import shutil, sys
        from unittest import mock
        ref = self.tmp/'player-reference'
        ref.mkdir()
        for name in ('manual-content.json', 'visuals.json', 'credits.json', 'keyboard-controls.html', 'field-guide.html'):
            _cc_copyfile(REF/name, ref/name)
        before = {p.name: p.read_bytes() for p in ref.iterdir()}
        staged_svg = lambda data, staged: (staged.update({ref/'vehicle-m113.svg': '<svg/>'}), ({}, {}))[1]
        with mock.patch.object(self.builder, 'REF', ref), mock.patch.object(self.builder, 'PDF', self.tmp/'pdf'), \
                mock.patch.object(self.builder, 'illustrations', staged_svg), \
                mock.patch.object(self.builder, 'field_pdf', side_effect=ValueError('Page overflow')), \
                mock.patch.object(Path, 'is_file', return_value=True), mock.patch.object(sys, 'argv', ['build']), \
                self.assertRaisesRegex(ValueError, 'Page overflow'):
            self.builder.main()
        self.assertEqual({p.name: p.read_bytes() for p in ref.iterdir()}, before)


if __name__ == '__main__':unittest.main()
