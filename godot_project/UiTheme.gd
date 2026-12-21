extends RefCounted
## SimLab design tokens and widget theme.
##
## Anodized obsidian-graphite precision-instrument palette: a quiet four-step
## neutral surface ladder with hairline dividers, titanium-white primary CTA
## buttons, and a restrained oscilloscope-teal signal color reserved strictly
## for live hardware state, waveforms, active indicators, and focus rings.

const STAGE := Color("0c0d0f")
const BG := Color("111316")
const PANEL := Color("16181c")
const CARD := Color("1c1f24")
const HOVER := Color("24282e")
const ACTIVE := Color("2c3138")
const LINE := Color("23272e")
const LINE_STRONG := Color("323740")
const BEVEL_TOP := Color(1, 1, 1, 0.07)
const INK := Color("eceef1")
const DIM := Color("9aa0a8")
const MUTE := Color("737b85")
const CTA := Color("e8eaee")
const CTA_HOVER := Color("f4f5f7")
const CTA_PRESSED := Color("ced3da")
const CTA_TEXT := Color("0f1114")
const ACCENT := Color("5cb5a5")
const ACCENT_TEXT := Color("0f1114")
const ACCENT_DEEP := Color("2d6d63")
const ACCENT_SOFT := Color(0.361, 0.710, 0.647, 0.12)
const WARN := Color("d49f54")
const ERROR := Color("cf6969")
const OK := Color("6eb08c")
const SHADOW := Color(0, 0, 0, 0.48)

const SYNTAX_KEYWORD := Color("8ab4d8")
const SYNTAX_NUMBER := Color("d6a76c")
const SYNTAX_FUNCTION := Color("7dc2b3")
const SYNTAX_STRING := Color("9ab892")
const SYNTAX_COMMENT := Color("666d76")

const UI_FONTS := ["Microsoft YaHei UI", "Segoe UI Variable Text", "Segoe UI", "Noto Sans CJK SC"]
const MONO_FONTS := ["Cascadia Mono", "Consolas", "DejaVu Sans Mono"]


static func ui_font(weight := 400) -> SystemFont:
    var face := SystemFont.new()
    face.font_names = PackedStringArray(UI_FONTS)
    face.font_weight = weight
    return face


static func mono_font() -> SystemFont:
    var face := SystemFont.new()
    face.font_names = PackedStringArray(MONO_FONTS)
    return face


static func box(bg: Color, radius := 0, pad_x := 0, pad_y := 0, border := Color.TRANSPARENT, width := 1) -> StyleBoxFlat:
    var skin := StyleBoxFlat.new()
    skin.bg_color = bg
    skin.set_corner_radius_all(radius)
    skin.anti_aliasing = true
    if border.a > 0.0:
        skin.border_color = border
        skin.set_border_width_all(width)
    skin.content_margin_left = pad_x
    skin.content_margin_right = pad_x
    skin.content_margin_top = pad_y
    skin.content_margin_bottom = pad_y
    return skin


static func callout(strip: Color, bg := CARD, radius := 4, pad_x := 12, pad_y := 10) -> StyleBoxFlat:
    var skin := box(bg, radius, pad_x, pad_y, strip, 0)
    skin.border_width_left = 2
    skin.border_color = strip
    skin.corner_radius_top_left = 2
    skin.corner_radius_bottom_left = 2
    return skin


static func cta_style(state := "normal", pad_x := 12, pad_y := 4) -> StyleBoxFlat:
    var fill := CTA_HOVER if state == "hover" else (CTA_PRESSED if state == "pressed" else CTA)
    return box(fill, 4, pad_x, pad_y)


static func popup_box() -> StyleBoxFlat:
    var skin := box(PANEL, 7, 20, 18, LINE_STRONG)
    skin.shadow_color = SHADOW
    skin.shadow_size = 18
    skin.shadow_offset = Vector2(0, 6)
    return skin


static func apply_c_syntax(syntax: CodeHighlighter) -> void:
    syntax.number_color = SYNTAX_NUMBER
    syntax.symbol_color = DIM
    syntax.function_color = SYNTAX_FUNCTION
    for word in ["void", "int", "char", "unsigned", "signed", "short", "long", "uint32_t", "uint16_t", "uint8_t", "int32_t", "struct", "enum", "typedef", "static", "const", "volatile", "return", "if", "else", "while", "for", "switch", "case", "break", "continue"]:
        syntax.add_keyword_color(word, SYNTAX_KEYWORD)
    syntax.add_color_region("//", "", SYNTAX_COMMENT, true)
    syntax.add_color_region("/*", "*/", SYNTAX_COMMENT)
    syntax.add_color_region("\"", "\"", SYNTAX_STRING)


static func build_theme() -> Theme:
    var t := Theme.new()
    var face := ui_font()
    t.default_font = face
    t.default_font_size = 13

    _labels(t)
    _buttons(t)
    _inputs(t)
    _popups(t)
    _containers(t)
    _text_views(t)
    return t


static func _labels(t: Theme) -> void:
    t.set_color("font_color", "Label", INK)
    t.set_color("font_shadow_color", "Label", Color.TRANSPARENT)
    t.set_color("default_color", "RichTextLabel", INK)
    t.set_font_size("normal_font_size", "RichTextLabel", 13)
    t.set_color("font_color", "TooltipLabel", INK)
    t.set_stylebox("panel", "TooltipPanel", box(Color("0e1013"), 4, 10, 6, LINE_STRONG))


static func _buttons(t: Theme) -> void:
    t.set_font("font", "Button", ui_font())
    t.set_font_size("font_size", "Button", 13)
    t.set_constant("h_separation", "Button", 6)
    t.set_stylebox("normal", "Button", box(CARD, 4, 10, 4, Color("262a31")))
    t.set_stylebox("hover", "Button", box(HOVER, 4, 10, 4, LINE_STRONG))
    t.set_stylebox("pressed", "Button", box(ACTIVE, 4, 10, 4, LINE_STRONG))
    t.set_stylebox("disabled", "Button", box(Color("15171b"), 4, 10, 4, Color("1f2329")))
    t.set_stylebox("focus", "Button", box(Color.TRANSPARENT, 4, 10, 4, Color(ACCENT, 0.55)))
    for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
        t.set_color(state, "Button", INK)
    t.set_color("font_disabled_color", "Button", Color("525861"))
    t.set_color("font_outline_color", "Button", Color.TRANSPARENT)
    for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
        t.set_color(state, "Button", DIM)
    t.set_color("icon_disabled_color", "Button", Color("434850"))

    t.set_font("font", "OptionButton", ui_font())
    t.set_font_size("font_size", "OptionButton", 13)
    t.set_constant("h_separation", "OptionButton", 6)
    t.set_stylebox("normal", "OptionButton", box(STAGE, 4, 9, 4, LINE))
    t.set_stylebox("hover", "OptionButton", box(Color("14171b"), 4, 9, 4, LINE_STRONG))
    t.set_stylebox("pressed", "OptionButton", box(CARD, 4, 9, 4, LINE_STRONG))
    t.set_stylebox("disabled", "OptionButton", box(Color("121417"), 4, 9, 4, Color("1f2328")))
    t.set_stylebox("focus", "OptionButton", box(Color.TRANSPARENT, 4, 9, 4, Color(ACCENT, 0.45)))
    for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
        t.set_color(state, "OptionButton", INK)
    t.set_color("font_disabled_color", "OptionButton", MUTE)

    t.set_color("font_color", "CheckBox", INK)
    t.set_color("font_hover_color", "CheckBox", INK)
    t.set_color("font_pressed_color", "CheckBox", INK)
    t.set_color("font_disabled_color", "CheckBox", MUTE)
    t.set_font_size("font_size", "CheckBox", 13)
    t.set_constant("h_separation", "CheckBox", 6)
    t.set_color("font_color", "CheckButton", INK)
    t.set_color("font_hover_color", "CheckButton", INK)
    t.set_color("font_pressed_color", "CheckButton", INK)


static func _inputs(t: Theme) -> void:
    t.set_font("font", "LineEdit", ui_font())
    t.set_font_size("font_size", "LineEdit", 13)
    t.set_stylebox("normal", "LineEdit", box(STAGE, 4, 9, 4, LINE))
    t.set_stylebox("focus", "LineEdit", box(STAGE, 4, 9, 4, ACCENT_DEEP))
    t.set_stylebox("read_only", "LineEdit", box(Color("121417"), 4, 9, 4, LINE))
    t.set_color("font_color", "LineEdit", INK)
    t.set_color("font_placeholder_color", "LineEdit", MUTE)
    t.set_color("font_uneditable_color", "LineEdit", DIM)
    t.set_color("caret_color", "LineEdit", ACCENT)
    t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.24))
    t.set_color("clear_button_color", "LineEdit", MUTE)
    t.set_color("clear_button_color_pressed", "LineEdit", DIM)

    t.set_stylebox("normal", "SpinBox", box(Color.TRANSPARENT, 0, 0, 0))
    t.set_color("font_color", "SpinBox", INK)


static func _popups(t: Theme) -> void:
    var frame := box(PANEL, 7, 16, 14, LINE_STRONG)
    frame.expand_margin_top = 36
    frame.shadow_color = SHADOW
    frame.shadow_size = 18
    frame.shadow_offset = Vector2(0, 6)
    t.set_stylebox("embedded_border", "Window", frame)
    t.set_stylebox("embedded_unfocused_border", "Window", frame)
    t.set_color("title_color", "Window", INK)
    t.set_stylebox("panel", "AcceptDialog", box(PANEL, 6, 20, 16, LINE))
    t.set_stylebox("panel", "ConfirmationDialog", box(PANEL, 6, 20, 16, LINE))

    t.set_stylebox("panel", "PopupPanel", popup_box())
    var menu_box := box(PANEL, 6, 6, 6, LINE_STRONG)
    menu_box.shadow_color = SHADOW
    menu_box.shadow_size = 16
    menu_box.shadow_offset = Vector2(0, 6)
    t.set_stylebox("panel", "PopupMenu", menu_box)
    t.set_stylebox("hover", "PopupMenu", box(HOVER, 4, 6, 4))
    t.set_stylebox("separator", "PopupMenu", box(LINE, 0, 0, 1))
    t.set_stylebox("labeled_separator_left", "PopupMenu", box(LINE, 0, 0, 0))
    t.set_stylebox("labeled_separator_right", "PopupMenu", box(LINE, 0, 0, 0))
    t.set_color("font_color", "PopupMenu", INK)
    t.set_color("font_hover_color", "PopupMenu", INK)
    t.set_color("font_separator_color", "PopupMenu", MUTE)
    t.set_color("font_disabled_color", "PopupMenu", Color("525861"))
    t.set_color("font_accelerator_color", "PopupMenu", MUTE)
    t.set_font_size("font_size", "PopupMenu", 13)
    t.set_constant("v_separation", "PopupMenu", 7)
    t.set_constant("item_start_padding", "PopupMenu", 10)
    t.set_constant("item_end_padding", "PopupMenu", 10)
    t.set_constant("h_separation", "PopupMenu", 18)


static func _containers(t: Theme) -> void:
    t.set_stylebox("panel", "PanelContainer", box(PANEL, 0))
    t.set_stylebox("panel", "Panel", box(PANEL, 0))
    t.set_constant("separation", "HSplitContainer", 8)
    t.set_constant("separation", "VSplitContainer", 8)
    t.set_stylebox("separator", "HSeparator", box(LINE, 0, 0, 0))
    t.set_stylebox("separator", "VSeparator", box(LINE, 0, 0, 0))

    t.set_stylebox("panel", "TabContainer", box(STAGE, 4, 6, 6, LINE))
    var tab_active := box(CARD, 3, 10, 4)
    tab_active.border_width_bottom = 2
    tab_active.border_color = ACCENT
    t.set_stylebox("tab_selected", "TabContainer", tab_active)
    t.set_stylebox("tab_unselected", "TabContainer", box(Color.TRANSPARENT, 3, 10, 4))
    t.set_stylebox("tab_hovered", "TabContainer", box(HOVER, 3, 10, 4))
    t.set_stylebox("tab_disabled", "TabContainer", box(Color.TRANSPARENT, 3, 10, 4))
    t.set_stylebox("tab_focus", "TabContainer", box(Color.TRANSPARENT, 0, 0, 0, Color(ACCENT, 0.35)))
    t.set_stylebox("panel", "TabBar", box(Color.TRANSPARENT, 0))
    t.set_stylebox("tab_selected", "TabBar", tab_active)
    t.set_stylebox("tab_unselected", "TabBar", box(Color.TRANSPARENT, 3, 10, 4))
    t.set_stylebox("tab_hovered", "TabBar", box(HOVER, 3, 10, 4))
    t.set_stylebox("tab_disabled", "TabBar", box(Color.TRANSPARENT, 3, 10, 4))
    t.set_color("font_selected_color", "TabBar", INK)
    t.set_color("font_unselected_color", "TabBar", DIM)
    t.set_color("font_hovered_color", "TabBar", INK)
    t.set_color("font_disabled_color", "TabBar", MUTE)
    t.set_font_size("font_size", "TabBar", 13)
    t.set_constant("h_separation", "TabBar", 4)
    t.set_constant("tab_separation", "TabBar", 4)

    t.set_stylebox("panel", "ItemList", box(STAGE, 4, 4, 4, LINE))
    t.set_stylebox("focus", "ItemList", box(Color.TRANSPARENT, 4, 0, 0, Color(ACCENT, 0.3)))
    t.set_stylebox("selected", "ItemList", box(HOVER, 3, 4, 2))
    t.set_stylebox("selected_focus", "ItemList", box(ACTIVE, 3, 4, 2))
    t.set_color("font_color", "ItemList", INK)
    t.set_color("font_selected_color", "ItemList", INK)

    t.set_stylebox("panel", "Tree", box(Color.TRANSPARENT, 0))
    t.set_stylebox("focus", "Tree", box(Color.TRANSPARENT, 4, 0, 0, Color(ACCENT, 0.3)))
    t.set_stylebox("selected", "Tree", box(CARD, 3, 2, 1))
    t.set_stylebox("selected_focus", "Tree", box(HOVER, 3, 2, 1))
    t.set_stylebox("cursor", "Tree", box(Color.TRANSPARENT, 3, 2, 1, ACCENT_DEEP))
    t.set_stylebox("cursor_unfocused", "Tree", box(Color.TRANSPARENT, 3, 2, 1, LINE_STRONG))
    t.set_stylebox("title_button_normal", "Tree", box(PANEL, 0, 4, 2))
    t.set_stylebox("title_button_hover", "Tree", box(HOVER, 0, 4, 2))
    t.set_stylebox("title_button_pressed", "Tree", box(ACTIVE, 0, 4, 2))
    t.set_color("font_color", "Tree", INK)
    t.set_color("font_selected_color", "Tree", INK)
    t.set_color("font_disabled_color", "Tree", MUTE)
    t.set_color("guide_color", "Tree", Color(LINE, 0.6))
    t.set_color("relationship_line_color", "Tree", LINE_STRONG)
    t.set_color("parent_hl_line_color", "Tree", ACCENT_DEEP)
    t.set_color("children_hl_line_color", "Tree", LINE_STRONG)
    t.set_font_size("font_size", "Tree", 13)
    t.set_constant("v_separation", "Tree", 5)
    t.set_constant("h_separation", "Tree", 8)
    t.set_constant("item_margin", "Tree", 8)

    for bar in ["VScrollBar", "HScrollBar"]:
        t.set_stylebox("scroll", bar, box(Color.TRANSPARENT, 3, 2, 2))
        t.set_stylebox("grabber", bar, box(Color("2e333b"), 3, 2, 2))
        t.set_stylebox("grabber_highlight", bar, box(Color("434a55"), 3, 2, 2))
        t.set_stylebox("grabber_pressed", bar, box(Color("555e6b"), 3, 2, 2))

    t.set_stylebox("panel", "CodeEdit", box(STAGE, 4, 6, 4, LINE))
    t.set_stylebox("focus", "CodeEdit", box(Color.TRANSPARENT, 4, 0, 0, Color(ACCENT, 0.28)))


static func _text_views(t: Theme) -> void:
    t.set_font("font", "TextEdit", mono_font())
    t.set_font_size("font_size", "TextEdit", 13)
    t.set_stylebox("normal", "TextEdit", box(STAGE, 4, 10, 7, LINE))
    t.set_stylebox("focus", "TextEdit", box(STAGE, 4, 10, 7, ACCENT_DEEP))
    t.set_stylebox("read_only", "TextEdit", box(STAGE, 4, 10, 7, LINE))
    t.set_color("font_color", "TextEdit", INK)
    t.set_color("font_readonly_color", "TextEdit", INK)
    t.set_color("font_placeholder_color", "TextEdit", MUTE)
    t.set_color("caret_color", "TextEdit", ACCENT)
    t.set_color("selection_color", "TextEdit", Color(ACCENT, 0.22))
    t.set_color("line_number_color", "TextEdit", MUTE)
    t.set_color("line_number_background_color", "TextEdit", Color.TRANSPARENT)
    t.set_constant("line_spacing", "TextEdit", 3)
