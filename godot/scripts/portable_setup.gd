extends SceneTree
## Portable setup uses the same frozen verifier/importer as the macOS launcher.
var thread: Thread
var busy := false
var installed := false
var message: Label
var progress: ProgressBar
var play: Button
var pc: Button
var genesis: Button
var recheck: Button
var dialog: FileDialog
var import_kind := ""
## A failed action's message, shown again after the recheck that follows it.
var held_error := ""
var runtime := OS.get_environment("ABRAMS_PYTHON")
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
const HeadingFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")
const STATUS_READY := Color("8fd07c")
const OUTPUT_TAIL_BYTES := 65536
var pc_state: Label
var genesis_state: Label
var layout_scale := 1.0
var _base_scale := 1.0
var _about_dialog: AcceptDialog
var window_fitted := false
var layout_shell: VBoxContainer
var layout_column: VBoxContainer

func _initialize() -> void:
    root.title = ProjectSettings.get_setting("application/config/name")
    # Setup uses native-sized controls, independent of the game canvas stretch.
    root.content_scale_size=Vector2i.ZERO
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    # Layout is authored for 820x700 and scaled to the desktop, as on macOS (Nell,
    # 16 October 2026: the fixed-size setup window read as very small). Headless
    # runs report no usable screen and keep 1x.
    var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen()).size
    var scale := 1.0
    if usable.x>0 and usable.y>0:
        scale = clampf(floorf(minf(usable.x*0.62/820.0, usable.y*0.85/700.0)*20.0)/20.0, 1.0, 3.0)
    _base_scale = scale
    layout_scale = scale
    root.content_scale_factor = scale
    root.min_size = Vector2i(Vector2(600, 420)*scale)
    # The OS window opens at the project's override size; a size set here is not
    # applied until it exists, so fit it on the first frame.
    _fit_window.call_deferred()
    root.close_requested.connect(_close)
    auto_accept_quit = false
    var background := ColorRect.new()
    background.color = Color("0a120d")
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.add_child(background)
    var kit_dir := OS.get_environment("ABRAMS_KIT_DIR")
    var directory := kit_dir if not kit_dir.is_empty() else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
    InterfaceTheme.apply_window_icon(directory)
    var cover_path := directory.path_join("branding/abrams-cover-remastered.png")
    if FileAccess.file_exists(cover_path):
        var image := Image.load_from_file(cover_path)
        if image!=null:
            var cover := TextureRect.new()
            cover.texture=ImageTexture.create_from_image(image)
            cover.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
            cover.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
            cover.modulate=Color(0.32,0.36,0.31,0.34)
            cover.mouse_filter=Control.MOUSE_FILTER_IGNORE
            cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
            root.add_child(cover)
            var scrim := ColorRect.new()
            scrim.color = Color(0.035, 0.060, 0.044, 0.62)
            scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
            scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
            root.add_child(scrim)
    var margin := MarginContainer.new()
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "top", "right", "bottom"]:
        margin.add_theme_constant_override("margin_" + side, 28)
    root.add_child(margin)
    margin.theme=InterfaceTheme.frontdoor_theme()
    var shell := VBoxContainer.new()
    shell.add_theme_constant_override("separation", 12)
    margin.add_child(shell)
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus = true
    shell.add_child(scroll)
    layout_shell = shell
    var column := VBoxContainer.new()
    layout_column = column
    # The window grows to its content, so status and error text never need a scrollbar.
    column.minimum_size_changed.connect(func(): _fit_height.call_deferred())
    column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    column.add_theme_constant_override("separation", 12)
    scroll.add_child(column)
    var header := HBoxContainer.new()
    header.add_theme_constant_override("separation",20)
    column.add_child(header)
    var icon_path := directory.path_join("branding/abrams-icon.png")
    if FileAccess.file_exists(icon_path):
        var icon := TextureRect.new()
        var icon_image := Image.load_from_file(icon_path)
        if icon_image!=null: icon.texture=ImageTexture.create_from_image(icon_image)
        icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        icon.custom_minimum_size=Vector2(100,100)
        header.add_child(icon)
    var titles := VBoxContainer.new()
    titles.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    titles.add_theme_constant_override("separation", 4)
    header.add_child(titles)
    var title_row := HBoxContainer.new()
    title_row.add_theme_constant_override("separation", 10)
    titles.add_child(title_row)
    var title_pip := ColorRect.new()
    title_pip.custom_minimum_size = Vector2(5, 26)
    title_pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    title_pip.color = InterfaceTheme.ACCENT
    title_row.add_child(title_pip)
    var title_lbl := _label(title_row, root.title.to_upper(), 34)
    title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    title_lbl.add_theme_font_override("font", HeadingFont)
    title_lbl.add_theme_color_override("font_color", InterfaceTheme.TEXT)
    var subtitle := _label(titles, "The original PC simulation, with remastered presentation.", 15)
    subtitle.add_theme_color_override("font_color",InterfaceTheme.MUTED)
    var credit := _label(titles,"Original game by Dynamix · Published by Electronic Arts",14)
    credit.add_theme_color_override("font_color", Color("c8cdb8"))
    var ver := _label(titles,"Version "+str(ProjectSettings.get_setting("application/config/version","development")),13)
    ver.add_theme_font_override("font", MonoFont)
    ver.add_theme_color_override("font_color", InterfaceTheme.ACCENT)
    var rule := ColorRect.new()
    rule.custom_minimum_size = Vector2(0, 1)
    rule.color = Color(InterfaceTheme.ACCENT, 0.36)
    column.add_child(rule)
    var pc_card := _card(column)
    pc_state=_heading(pc_card, "Original PC game · Required", 22, InterfaceTheme.ACCENT)
    var pc_desc := _label(pc_card,"Choose the extracted folder containing ABRAMS.COM and SIM.EXE. Supported files are verified and copied; your source stays unchanged.",15)
    pc_desc.add_theme_color_override("font_color", Color("c6ccb8"))
    pc = _button(pc_card, "Choose PC folder…", func(): _pick("pc"))
    var genesis_card := _card(column)
    genesis_state=_heading(genesis_card,"Genesis presentation · Optional",22, InterfaceTheme.ACCENT)
    var gen_desc := _label(genesis_card,"Add an original Genesis ROM for its artwork. Import the PC game first. Neither original game is bundled.",15)
    gen_desc.add_theme_color_override("font_color", Color("c6ccb8"))
    genesis = _button(genesis_card, "Add Genesis ROM…", func(): _pick("genesis"))
    message = _label(column, "Checking local installation…", 15)
    message.add_theme_font_override("font", MonoFont)
    message.add_theme_color_override("font_color", InterfaceTheme.TEXT)
    progress = ProgressBar.new()
    progress.indeterminate = true
    progress.show_percentage = false
    progress.custom_minimum_size = Vector2(0, 10)
    progress.visible = false
    column.add_child(progress)
    recheck = _button(shell, "Recheck installation", func(): _request(["--status"]))
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    shell.add_child(row)
    _button(row,"Keyboard controls",func(): _reference("keyboard-controls.html"))
    _button(row,"Field guide",func(): _reference("field-guide.html"))
    _button(row,"About",_about)
    play = _button(row, "Play", func(): _request(["--play"]))
    play.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    _style_primary_button(play)
    var link := LinkButton.new()
    link.text = "View project on GitHub"
    link.add_theme_font_override("font", MonoFont)
    link.add_theme_font_size_override("font_size", 13)
    link.pressed.connect(func(): OS.shell_open("https://github.com/NellInc/Abrams"))
    column.add_child(link)
    dialog = FileDialog.new()
    dialog.theme=InterfaceTheme.frontdoor_theme()
    dialog.use_native_dialog = DisplayServer.get_name() != "headless"
    dialog.access = FileDialog.ACCESS_FILESYSTEM
    dialog.size = Vector2i(720, 480)
    dialog.dir_selected.connect(func(path): _request(["--game", path]))
    dialog.file_selected.connect(func(path): _request(["--genesis", path]))
    root.add_child(dialog)
    _request(["--status"])

func _fit_window() -> void:
    # Width first: wrapped text takes its height from the final width.
    root.size = Vector2i(Vector2(820, 700)*layout_scale)
    await process_frame
    window_fitted = true
    _fit_height()
    root.move_to_center()

# Sizes the window to its whole content (two 28-unit margins, the card column and the
# button rows), so nothing scrolls. A screen too short for that shrinks the scale.
func _fit_height() -> void:
    if not window_fitted: return
    # Eight units of slack absorb rounding, so the scrollbar never appears for a pixel.
    var needed := 64.0 + layout_column.get_combined_minimum_size().y + layout_shell.get_combined_minimum_size().y
    var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen()).size
    var previous_scale := layout_scale
    var next_scale := _base_scale
    if usable.y>0 and needed*next_scale>usable.y*0.92:
        next_scale = clampf(usable.y*0.92/needed, 0.75, _base_scale)
    var scale_changed := not is_equal_approx(next_scale, previous_scale)
    if scale_changed:
        layout_scale = next_scale
        root.content_scale_factor = layout_scale
        root.min_size = Vector2i(Vector2(600, 420)*layout_scale)
    var fitted_h := ceili(maxf(needed, 420.0)*layout_scale)
    if usable.y>0: fitted_h = mini(fitted_h, usable.y)
    var target_w := roundi(820*layout_scale)
    var user_extra := maxi(0, root.size.x - roundi(820*previous_scale))
    var fitted_w := target_w + roundi(float(user_extra) * (layout_scale / previous_scale)) if scale_changed else maxi(root.size.x, target_w)
    if usable.x>0: fitted_w = mini(fitted_w, usable.x)
    var fitted := Vector2i(fitted_w, fitted_h)
    if root.size!=fitted: root.size = fitted

func _card(parent: Node) -> VBoxContainer:
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel", InterfaceTheme.card_style(0.94, false))
    parent.add_child(panel)
    var stack := VBoxContainer.new()
    stack.add_theme_constant_override("separation",8)
    panel.add_child(stack)
    return stack

func _heading(parent: Node, text: String, size: int, color: Color) -> Label:
    var label := _label(parent, text, size)
    label.add_theme_font_override("font", HeadingFont)
    label.add_theme_color_override("font_color", color)
    return label

func _style_primary_button(button: Button) -> void:
    button.add_theme_font_override("font", HeadingFont)
    button.add_theme_font_size_override("font_size", 21)
    button.add_theme_color_override("font_color", Color("0c160e"))
    button.add_theme_color_override("font_hover_color", Color("0c160e"))
    button.add_theme_color_override("font_focus_color", Color("0c160e"))
    button.add_theme_color_override("font_pressed_color", Color("0c160e"))
    for state in ["normal", "hover", "pressed"]:
        var st := StyleBoxFlat.new()
        st.bg_color = Color("f4ca78") if state == "hover" else (Color("c89342") if state == "pressed" else InterfaceTheme.ACCENT)
        st.border_color = Color("f7dfb0") if state == "hover" else InterfaceTheme.ACCENT
        st.set_border_width_all(1)
        st.set_corner_radius_all(4)
        st.content_margin_left = 18; st.content_margin_right = 18
        st.content_margin_top = 9; st.content_margin_bottom = 9
        button.add_theme_stylebox_override(state, st)

func _reference(name: String) -> void:
    InterfaceTheme.show_reference(root,name)

func _label(parent: Node, text: String, size: int) -> Label:
    var label := Label.new()
    label.text = text
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.add_theme_font_size_override("font_size", size)
    parent.add_child(label)
    return label

func _button(parent: Node, text: String, callback: Callable) -> Button:
    var button := Button.new()
    button.text = text
    button.add_theme_font_override("font", MonoFont)
    button.add_theme_font_size_override("font_size", 14)
    button.pressed.connect(callback)
    parent.add_child(button)
    return button

func _pick(kind: String) -> void:
    if busy: return
    import_kind = kind
    dialog.clear_filters()
    if kind == "genesis":
        dialog.add_filter("*.md, *.bin, *.gen", "Raw Genesis ROM (verified revision)")
    dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR if kind == "pc" else FileDialog.FILE_MODE_OPEN_FILE
    dialog.title = "Choose extracted folder containing ABRAMS.COM and SIM.EXE" if kind == "pc" else "Choose original raw Genesis ROM (.md, .bin, .gen)"
    dialog.popup_centered()

func _sync_controls() -> void:
    if progress:
        progress.visible = busy
    play.disabled = busy or not installed
    pc.disabled = busy
    genesis.disabled = busy or not installed
    recheck.disabled = busy
    pc_state.text="Original PC game · Verified" if installed else "Original PC game · Required"
    pc_state.add_theme_color_override("font_color", STATUS_READY if installed else InterfaceTheme.ACCENT)
    # A button disabled while focused keeps focus, so Enter would do nothing.
    var focused := root.gui_get_focus_owner()
    if not busy and (focused == null or (focused is BaseButton and focused.disabled)):
        if installed: play.grab_focus.call_deferred()
        else: pc.grab_focus.call_deferred()

func _failed(text: String) -> void:
    busy = false
    installed = false
    held_error = ""
    message.text = text
    genesis_state.text = "Genesis presentation · Optional"
    genesis_state.add_theme_color_override("font_color", InterfaceTheme.ACCENT)
    _sync_controls()
    if "--setup-smoke" in OS.get_cmdline_user_args(): quit(1)

func _runtime_available() -> bool:
    return runtime != "" and FileAccess.file_exists(runtime)

func _start_worker(work: Callable) -> Error:
    return thread.start(work)

func _request(arguments: Array) -> void:
    if busy: return
    if not _runtime_available():
        _failed("The bundled runtime is missing. Restore or reinstall the portable package, then choose Recheck installation. Your originals and saves are unchanged.")
        return
    busy = true
    _sync_controls()
    # A first launch prepares its installation (minutes) before the window opens.
    message.text = "Preparing and starting the game. A first launch can take a few minutes before its window opens; close the game window to return here." if "--play" in arguments else "Verifying originals and installation…"
    thread = Thread.new()
    var error := _start_worker(func():
        var result := _run_runtime(PackedStringArray(["--launcher", "--invoke"] + arguments))
        _completed.call_deferred(result[0], result[1], arguments[0]))
    if error != OK:
        thread = null
        _failed("Setup could not start verification (error %d). Close unused applications and choose Recheck installation." % error)

## Worker-thread request. OS.execute with an output array goes through
## /bin/sh on Linux and macOS, which would expand $, backticks and quotes in a
## chosen folder or ROM path. execute_with_pipe uses fork/exec, with no shell.
## Both pipes are drained so a full stderr pipe cannot stall the runtime.
func _run_runtime(arguments: PackedStringArray) -> Array:
    var process: Dictionary = OS.execute_with_pipe(runtime, arguments, false)
    if process.is_empty():
        return [-1, "Setup could not start the bundled runtime. Restore the portable package, then choose Recheck installation."]
    var stdio: FileAccess = process.stdio
    var errors: FileAccess = process.stderr
    var pid := int(process.pid)
    var output := PackedByteArray()
    var diagnostics := PackedByteArray()
    while true:
        var running := OS.is_process_running(pid)
        var chunk := stdio.get_buffer(65536)
        var error_chunk := errors.get_buffer(65536)
        output.append_array(chunk)
        if output.size() > OUTPUT_TAIL_BYTES:
            output = output.slice(output.size() - OUTPUT_TAIL_BYTES)
        diagnostics.append_array(error_chunk)
        if diagnostics.size() > OUTPUT_TAIL_BYTES:
            diagnostics = diagnostics.slice(diagnostics.size() - OUTPUT_TAIL_BYTES)
        if chunk.is_empty() and error_chunk.is_empty():
            # Read once more after exit, so nothing written before it is lost.
            if not running: break
            OS.delay_msec(10)
    stdio.close()
    errors.close()
    var code := OS.get_process_exit_code(pid)
    var text := output.get_string_from_utf8()
    # Success replies are JSON on stdout; a silent failure may explain itself on stderr.
    if code != 0 and text.strip_edges() == "": text = diagnostics.get_string_from_utf8()
    return [code, text]

func _valid_status(result: Variant) -> bool:
    return result is Dictionary and typeof(result.get("pc_installed")) == TYPE_BOOL and typeof(result.get("genesis_enabled")) == TYPE_BOOL

static func _json_text(result: Variant, key: String, fallback: String) -> String:
    if not result is Dictionary:
        return fallback
    var value: Variant = (result as Dictionary).get(key)
    if value is String and not (value as String).strip_edges().is_empty():
        return value as String
    return fallback

## request is the runtime operation: --status, --play, --game or --genesis.
func _completed(code: int, output: String, request: String) -> void:
    if thread != null:
        thread.wait_to_finish()
        thread = null
    busy = false
    if request == "--play" and code == 0:
        _request(["--status"])
        return
    var result: Variant = JSON.parse_string(output)
    if code != 0 and request != "--status":
        # A failed game, import or close changes nothing already verified. Keep
        # its message, then recheck so the card and buttons show the real state
        # instead of disabling Play on an intact installation.
        held_error = _json_text(result, "error", output)
        if held_error.strip_edges() == "": held_error = "That action failed. Your originals and saves are unchanged."
        _request(["--status"])
        return
    installed = false
    genesis_state.text = "Genesis presentation · Optional"
    genesis_state.add_theme_color_override("font_color", InterfaceTheme.ACCENT)
    if code != 0:
        message.text = _json_text(result, "error", output)
        if message.text.strip_edges() == "": message.text = "Setup failed. Choose Recheck installation to try again."
    elif _valid_status(result):
        installed = result.pc_installed
        message.text = "Ready. Your original files and saved profiles stay outside this installation." if installed else "Choose the supported original PC game folder to begin."
        var problem: String = _json_text(result, "problem", "")
        if not problem.is_empty(): message.text = problem
        genesis_state.text="Genesis presentation · Enabled" if installed and result.genesis_enabled else "Genesis presentation · Optional"
        genesis_state.add_theme_color_override("font_color", STATUS_READY if installed and result.genesis_enabled else InterfaceTheme.ACCENT)
    else:
        message.text = "Setup returned an unexpected response. Choose Recheck installation. Existing saves have been preserved."
    # The recheck after a failed action shows that action's error, not "Ready".
    if code == 0 and _valid_status(result) and not held_error.is_empty(): message.text = held_error
    held_error = ""
    _sync_controls()
    if "--setup-smoke" in OS.get_cmdline_user_args():
        if code != 0 or installed or not _valid_status(result):
            quit(1)
        else:
            _about()
            # CI requires this receipt: Godot exits 0 even when a script fails to parse.
            create_timer(0.1).timeout.connect(func():
                print("PORTABLE_SETUP_SMOKE: PASS")
                quit())

func _about() -> void:
    if is_instance_valid(_about_dialog):
        _about_dialog.move_to_foreground()
        _about_dialog.grab_focus()
        return
    var about := AcceptDialog.new()
    _about_dialog = about
    about.theme=InterfaceTheme.frontdoor_theme()
    about.dialog_autowrap=true
    about.title = "About " + str(ProjectSettings.get_setting("application/config/name"))
    about.dialog_text = "Original game by Dynamix\nPublished by Electronic Arts\nFan Remastered by Nell Watson\nDedicated to David “Ming” Kenny\n\nIndependent, unofficial fan remaster. Original copyrights and trademarks remain with their respective rights holders. This project asserts no ownership or moral rights over the original game content and is not affiliated with or endorsed by its rights holders.\n\nRemaster contributions are free under the licences supplied in the notices folder. Original game content is required separately.\n\nhttps://github.com/NellInc/Abrams"
    root.add_child(about)
    about.popup_centered(Vector2i(600, 420))
    var dismiss := func():
        if _about_dialog == about: _about_dialog = null
        if is_instance_valid(about): about.queue_free()
    about.confirmed.connect(dismiss)
    about.close_requested.connect(dismiss)
    about.canceled.connect(dismiss)
    var credits_button := about.add_button("Original game credits",false,"credits")
    credits_button.pressed.connect(func():
        about.hide()
        dismiss.call()
        InterfaceTheme.show_reference(root,"credits"))

func _close() -> void:
    if busy:
        message.text = "Please wait for the game to start and then close its window, or wait for verification to finish, before quitting."
    else:
        quit()
