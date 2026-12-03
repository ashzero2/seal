package app.shuin.editor

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.text.Editable
import android.text.InputType
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextWatcher
import android.os.Build
import android.text.method.TransformationMethod
import android.text.style.LineBreakConfigSpan
import android.text.style.UpdateLayout
import android.util.AttributeSet
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import app.shuin.core.FormatCommand
import app.shuin.core.ShuinCore
import app.shuin.core.TextFormat
import kotlin.math.max
import kotlin.math.min

// The text is plain markdown and is never changed to style it. Styling lives in `styles`, a mirror
// with the same length as the text, recomputed per paragraph after edits and caret moves.
@SuppressLint("AppCompatCustomView")
class ShuinEditText @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) :
    EditText(context, attrs) {

    private var ready = false
    private var suppress = false
    private var t = EditorTheme(context)
    private var styler = SpanStyler(t)
    private var styles = SpannableStringBuilder()
    private val reflow = ReflowSpan()
    private var starts = intArrayOf(0)
    private var roles = arrayOf(FenceRole.NONE)
    private var revealFirst = -1
    private var revealLast = -1
    private var editStart = -1
    private var editEnd = -1
    private var inEdit = false
    private var mutating = false
    private var snapping = false
    private var pendingNewline = -1
    private var pendingPrefixDelete: IntArray? = null
    private var lastCaret = -1
    private var tagAnchor = -1
    private var tagQuery: String? = null
    private var boxDown: Int = -1

    val stats = RestyleStats()
    var onTagQuery: ((String?) -> Unit)? = null

    /** The full text after each edit the user makes; not called for [setMarkdown] or [adoptText]. */
    var onTextChanged: ((String) -> Unit)? = null
    private var adopting = false

    var readOnly: Boolean = false
        set(value) {
            if (value == field) return
            field = value
            isFocusable = !value
            isFocusableInTouchMode = !value
            isCursorVisible = !value
            if (value) clearFocus()
        }

    private val decorRect = RectF()
    private val decorPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val metrics = Paint.FontMetrics()

    private class ReflowSpan : UpdateLayout

    // The editor sizes the caret to the whole line box, which includes heading and paragraph spacing;
    // draw it at the text's own height instead.
    private inner class Caret : Drawable() {
        private val paint = Paint().apply { color = t.accent }
        private val fm = Paint.FontMetrics()

        override fun draw(canvas: Canvas) {
            val b = bounds
            val layout = layout
            if (layout == null) {
                canvas.drawRect(b, paint)
                return
            }
            val line = layout.getLineForVertical(b.exactCenterY().toInt())
            val at = selectionEnd.coerceIn(0, styles.length)
            paint.textSize = styles.getSpans(at, at, SizeSpan::class.java).lastOrNull()?.px ?: t.body
            paint.getFontMetrics(fm)
            val baseline = layout.getLineBaseline(line).toFloat()
            canvas.drawRect(b.left.toFloat(), baseline + fm.ascent, b.right.toFloat(), baseline + fm.descent, paint)
        }

        override fun getIntrinsicWidth() = t.dp(2f).toInt()
        override fun setAlpha(alpha: Int) { paint.alpha = alpha }
        override fun setColorFilter(colorFilter: ColorFilter?) { paint.colorFilter = colorFilter }
        @Deprecated("Deprecated in Java")
        override fun getOpacity() = PixelFormat.TRANSLUCENT
    }

    private val watcher = object : TextWatcher {
        override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) {
            if (!ready || suppress) return
            inEdit = true
            if (!mutating && !adopting && count > 0 && after == 0) {
                // Deleting into always-hidden list syntax (backspace at an item's start) removes all of it.
                for (p in styles.getSpans(start, start + count, PrefixSpan::class.java)) {
                    val ps = styles.getSpanStart(p)
                    val pe = styles.getSpanEnd(p)
                    if (start > ps && start + count == pe) pendingPrefixDelete = intArrayOf(ps, start)
                }
            }
            // Before the change, so the layout's own reflow already sees the shifted styles.
            styles.replace(start, start + count, " ".repeat(after))
        }

        override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) {
            if (!ready || suppress) return
            editStart = if (editStart < 0) start else min(editStart, start)
            editEnd = max(editEnd, start + count)
            if (!mutating && !adopting && before == 0 && count == 1 && s[start] == '\n') pendingNewline = start
        }

        override fun afterTextChanged(s: Editable) {
            if (!ready || suppress || mutating) return
            followUpEdits(s)
            restyleAfterEdit(s)
            inEdit = false
            updateTagQuery()
            if (!adopting) onTextChanged?.invoke(s.toString())
        }
    }

    init {
        background = null
        setTextColor(t.text)
        highlightColor = t.selection
        setTextSize(TypedValue.COMPLEX_UNIT_PX, t.body)
        setLineSpacing(t.lineSpacing, 1f)
        gravity = Gravity.TOP or Gravity.START
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
            InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
        imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN
        isVerticalScrollBarEnabled = true
        isSaveEnabled = false
        val side = t.dp(20f).toInt()
        // TextView clips text to its padding box, so bottom padding can't double as overscroll room.
        setPadding(side, t.dp(12f).toInt(), side, t.dp(16f).toInt())
        textCursorDrawable = Caret()
        transformationMethod = object : TransformationMethod {
            override fun getTransformation(source: CharSequence, view: View): CharSequence =
                if (source is Spanned && source.length == styles.length) StyledText(source, styles) else source

            override fun onFocusChanged(
                view: View, sourceText: CharSequence, focused: Boolean, direction: Int, rect: android.graphics.Rect?,
            ) {}
        }
        addTextChangedListener(watcher)
        ready = true
    }

    /** Call before [setMarkdown]: sizes and colours are baked into the styles it builds. */
    fun configure(theme: EditorTheme, checksSpelling: Boolean) {
        t = theme
        styler = SpanStyler(t)
        setTextColor(t.text)
        highlightColor = t.selection
        setTextSize(TypedValue.COMPLEX_UNIT_PX, t.body)
        setLineSpacing(t.lineSpacing, 1f)
        textCursorDrawable = Caret()
        val base = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        inputType = base or if (checksSpelling) InputType.TYPE_TEXT_FLAG_AUTO_CORRECT else InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
    }

    fun setMarkdown(markdown: String) {
        val t0 = System.nanoTime()
        styles = SpannableStringBuilder(markdown)
        starts = lineStarts(markdown)
        roles = fenceRoles(markdown)
        revealFirst = -1
        revealLast = -1
        restyle(markdown, BooleanArray(starts.size) { true }, nudge = false)
        suppress = true
        setText(markdown, BufferType.EDITABLE)
        setSelection(0)
        suppress = false
        stats.loadMs = (System.nanoTime() - t0) / 1e6
    }

    /**
     * Replaces the text with [markdown] (e.g. a merge with a sync) by editing only the part that differs,
     * so the caret and the keyboard's state outside that part are kept.
     */
    fun adoptText(markdown: String) {
        val e = editableText ?: return
        val current = e.toString()
        if (current == markdown) return
        var prefix = 0
        val shortest = min(current.length, markdown.length)
        while (prefix < shortest && current[prefix] == markdown[prefix]) prefix++
        var suffix = 0
        while (suffix < shortest - prefix &&
            current[current.length - 1 - suffix] == markdown[markdown.length - 1 - suffix]
        ) {
            suffix++
        }
        adopting = true
        BaseInputConnection.removeComposingSpans(e)
        e.replace(prefix, current.length - suffix, markdown, prefix, markdown.length - suffix)
        adopting = false
        context.getSystemService(InputMethodManager::class.java)?.restartInput(this)
    }

    // MARK: Restyling

    private fun restyleAfterEdit(s: Editable) {
        val t0 = System.nanoTime()
        val text = s.toString()
        val newStarts = lineStarts(text)
        val newRoles = fenceRoles(text)
        val dirty = BooleanArray(newStarts.size)
        val a = lineOf(newStarts, editStart.coerceIn(0, text.length))
        val b = lineOf(newStarts, editEnd.coerceIn(0, text.length))
        for (i in max(0, a - 1)..min(newStarts.size - 1, b + 1)) dirty[i] = true
        // An opened or closed fence restyles every line whose role it changed, however far away.
        val delta = newStarts.size - starts.size
        for (i in newStarts.indices) {
            val old = if (i < a) i else i - delta
            if (old !in roles.indices || roles[old] != newRoles[i]) dirty[i] = true
        }
        markReveal(dirty, newStarts)
        starts = newStarts
        roles = newRoles
        editStart = -1
        editEnd = -1
        val changed = restyle(text, dirty, nudge = true)
        stats.record(System.nanoTime() - t0, dirty.count { it }, changed)
    }

    // FenceRole's order matches the core's FenceLine raw values.
    private fun fenceRoles(text: String): Array<FenceRole> =
        ShuinCore.fenceRoles(text).map { FenceRole.entries[it] }.toTypedArray()

    private fun markReveal(dirty: BooleanArray, lineStarts: IntArray) {
        for (i in revealFirst..revealLast) if (i in dirty.indices) dirty[i] = true
        val (first, last) = selectionLines(lineStarts)
        for (i in first..last) if (i in dirty.indices) dirty[i] = true
    }

    private fun selectionLines(lineStarts: IntArray): Pair<Int, Int> {
        if (!hasFocus() || selectionStart < 0) return -1 to -2
        return lineOf(lineStarts, selectionStart) to lineOf(lineStarts, selectionEnd)
    }

    // Restyles contiguous runs of dirty lines, changing only the spans that differ. Returns how many changed.
    private fun restyle(text: String, dirty: BooleanArray, nudge: Boolean): Int {
        val (selFirst, selLast) = selectionLines(starts)
        val wanted = ArrayList<Placed>()
        var changed = 0
        var i = 0
        while (i < dirty.size) {
            if (!dirty[i]) { i++; continue }
            var j = i
            while (j + 1 < dirty.size && dirty[j + 1]) j++
            wanted.clear()
            for (k in i..j) {
                val ls = starts[k]
                val next = if (k + 1 < starts.size) starts[k + 1] else text.length
                val le = if (k + 1 < starts.size) next - 1 else text.length
                val line = text.substring(ls, le)
                val revealed = k in selFirst..selLast
                val endsQuote = k + 1 >= starts.size || !isQuoteLine(text, starts[k + 1])
                val code = ShuinCore.lineSyntax(
                    line, roles[k].ordinal, k == 0,
                    if (revealed) (selectionStart - ls).coerceIn(0, line.length) else -1,
                    if (revealed) (selectionEnd - ls).coerceIn(0, line.length) else -1,
                )
                styler.place(LineSyntaxDecoder.decode(code, line, k == 0, endsQuote), ls, line.length, next, wanted)
            }
            val from = starts[i]
            val to = if (j + 1 < starts.size) starts[j + 1] else text.length
            val n = applyDiff(from, to, wanted)
            changed += n
            // The mirror has no layout watching it: one reflow of the block applies its new styles.
            val e = editableText
            if (nudge && n > 0 && e != null && to > from) {
                e.setSpan(reflow, from, to, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                e.removeSpan(reflow)
            }
            i = j + 1
        }
        revealFirst = selFirst
        revealLast = selLast
        if (nudge && changed > 0) invalidate()
        return changed
    }

    private data class Key(val span: Any, val start: Int, val end: Int)

    private fun applyDiff(from: Int, to: Int, wanted: List<Placed>): Int {
        val s = styles
        val pool = HashMap<Key, ArrayDeque<Any>>()
        for (span in s.getSpans(from, to, ShuinSpan::class.java)) {
            val a = s.getSpanStart(span)
            val b = s.getSpanEnd(span)
            if (b <= from && a < from) continue  // the previous line's span, only touching this block
            if (a >= to && to > from) continue
            pool.getOrPut(Key(span, a, b)) { ArrayDeque() }.add(span)
        }
        if (Build.VERSION.SDK_INT >= 35) {
            for (span in s.getSpans(from, to, LineBreakConfigSpan::class.java)) {
                val a = s.getSpanStart(span)
                val b = s.getSpanEnd(span)
                if (a < from || (a >= to && to > from)) continue
                pool.getOrPut(Key(NoBreakSpan(), a, b)) { ArrayDeque() }.add(span)
            }
        }
        var changed = 0
        for (w in wanted) {
            val q = pool[Key(w.span, w.start, w.end)]
            if (q != null && q.isNotEmpty()) {
                q.removeFirst()
            } else {
                val span = if (w.span is NoBreakSpan && Build.VERSION.SDK_INT >= 35) {
                    LineBreakConfigSpan.createNoBreakSpan()
                } else {
                    w.span
                }
                s.setSpan(span, w.start, w.end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                changed++
            }
        }
        for (q in pool.values) for (span in q) {
            s.removeSpan(span)
            changed++
        }
        return changed
    }

    private fun isQuoteLine(text: String, start: Int): Boolean {
        var i = start
        while (i < text.length && (text[i] == ' ' || text[i] == '\t')) i++
        return i < text.length && text[i] == '>'
    }

    // MARK: Edits that follow an edit (lists)

    private fun followUpEdits(s: Editable) {
        pendingPrefixDelete?.let { (a, b) ->
            pendingPrefixDelete = null
            mutating = true
            s.delete(a, b)
            mutating = false
        }
        if (pendingNewline >= 0) {
            val nl = pendingNewline
            pendingNewline = -1
            continueList(s, nl)
        }
    }

    private fun continueList(s: Editable, nl: Int) {
        if (nl > s.length - 1) return
        var ls = nl
        while (ls > 0 && s[ls - 1] != '\n') ls--
        val prefix = styles.getSpans(ls, ls, PrefixSpan::class.java).firstOrNull { styles.getSpanStart(it) == ls }
            ?: return
        val pe = styles.getSpanEnd(prefix)
        if (nl < pe) return
        var lineEnd = nl + 1
        while (lineEnd < s.length && s[lineEnd] != '\n') lineEnd++
        mutating = true
        if (nl == pe && lineEnd == nl + 1) {
            s.delete(ls, nl + 1)  // Enter on an empty item ends the list
        } else {
            s.insert(nl + 1, continuation(s.subSequence(ls, pe).toString()))
        }
        mutating = false
    }

    private fun continuation(prefix: String): String {
        val m = Regex("^([ \\t]*)([-*+]|([0-9]+)\\.)([ \\t]+)(\\[[ xX]\\][ \\t]*)?").find(prefix) ?: return ""
        val (indent, marker, number, gap, box) = m.destructured
        val nextMarker = if (number.isNotEmpty()) "${number.toInt() + 1}." else marker
        return indent + nextMarker + gap + (if (box.isNotEmpty()) "[ ] " else "")
    }

    // MARK: Caret

    override fun onSelectionChanged(selStart: Int, selEnd: Int) {
        super.onSelectionChanged(selStart, selEnd)
        if (!ready || suppress || inEdit) return
        if (!snapping && selStart == selEnd && snapOutOfPrefix(selStart)) return
        lastCaret = selStart
        restyleReveal()
        updateTagQuery()
    }

    // List syntax stays hidden at the caret, so keep the caret out of it; stepping left leaves the line.
    private fun snapOutOfPrefix(c: Int): Boolean {
        for (p in styles.getSpans(c, c, PrefixSpan::class.java)) {
            val ps = styles.getSpanStart(p)
            val pe = styles.getSpanEnd(p)
            if (c in ps until pe) {
                val target = if (lastCaret == pe && c == pe - 1 && ps > 0) ps - 1 else pe
                snapping = true
                setSelection(target)
                snapping = false
                return true
            }
        }
        return false
    }

    override fun onFocusChanged(focused: Boolean, direction: Int, previouslyFocusedRect: android.graphics.Rect?) {
        super.onFocusChanged(focused, direction, previouslyFocusedRect)
        if (ready && !suppress) restyleReveal()
    }

    private fun restyleReveal() {
        val e = editableText ?: return
        val text = e.toString()
        if (styles.length != text.length || starts.last() > text.length) return
        val t0 = System.nanoTime()
        val dirty = BooleanArray(starts.size)
        markReveal(dirty, starts)
        if (dirty.none { it }) return
        val changed = restyle(text, dirty, nudge = true)
        stats.record(System.nanoTime() - t0, dirty.count { it }, changed)
    }

    // MARK: Tag autocomplete

    private fun updateTagQuery() {
        val q = currentTagQuery()
        if (q != tagQuery) {
            tagQuery = q
            onTagQuery?.invoke(q)
        }
    }

    private fun currentTagQuery(): String? {
        val s = text ?: return null
        val c = selectionStart
        if (c != selectionEnd || c <= 0) return null
        var h = c - 1
        while (h >= 0 && s[h] != '#' && !s[h].isWhitespace()) h--
        if (h < 0 || s[h] != '#' || (h > 0 && !s[h - 1].isWhitespace()) || c - h > 40) return null
        if (roles.getOrNull(lineOf(starts, h)) != FenceRole.NONE) return null
        tagAnchor = h
        return s.substring(h + 1, c)
    }

    fun knownTags(): List<String> {
        val text = text?.toString() ?: return emptyList()
        return ShuinCore.tags(text).split('\n').filter { it.isNotEmpty() }
    }

    fun suggestTags(query: String): List<String> =
        knownTags().filter { it.startsWith(query, ignoreCase = true) && !it.equals(query, ignoreCase = true) }.take(8)

    fun completeTag(path: String) {
        val e = editableText ?: return
        val c = selectionStart
        if (tagAnchor < 0 || tagAnchor >= c) return
        val insert = "#" + path + (if (' ' in path) "#" else "") + " "
        // The keyboard is composing the partial tag; drop that state so it can't re-commit the old word.
        BaseInputConnection.removeComposingSpans(e)
        e.replace(tagAnchor, c, insert)
        setSelection(tagAnchor + insert.length)
        context.getSystemService(InputMethodManager::class.java)?.restartInput(this)
    }

    // MARK: Formatting

    /** Applies a format command as an ordinary edit (undo and saving see normal typing); false if it did nothing. */
    fun applyFormat(command: FormatCommand): Boolean {
        val e = editableText ?: return false
        if (readOnly) return false
        val start = selectionStart.coerceAtLeast(0)
        val end = selectionEnd.coerceAtLeast(0)
        val reindent = command == FormatCommand.Indent || command == FormatCommand.Outdent
        // As on the Mac: inside a code block markers are literal text, so only indenting applies.
        if (!reindent && (isCode(e, start) || isCode(e, end))) return false
        val edit = TextFormat.edit(command, e.toString(), start, end) ?: return false
        BaseInputConnection.removeComposingSpans(e)
        e.replace(edit.rangeStart, edit.rangeEnd, edit.replacement)
        setSelection(edit.selectionStart.coerceIn(0, e.length), edit.selectionEnd.coerceIn(0, e.length))
        context.getSystemService(InputMethodManager::class.java)?.restartInput(this)
        return true
    }

    // The Mac's shortcuts, with Ctrl for Cmd and Alt for Option.
    override fun onKeyShortcut(keyCode: Int, event: KeyEvent): Boolean {
        val shift = event.isShiftPressed
        val alt = event.isAltPressed
        val command = when (keyCode) {
            KeyEvent.KEYCODE_B -> FormatCommand.Bold.takeIf { !shift }
            KeyEvent.KEYCODE_I -> FormatCommand.Italic.takeIf { !shift }
            KeyEvent.KEYCODE_K -> FormatCommand.Link.takeIf { !shift }
            KeyEvent.KEYCODE_H -> FormatCommand.Highlight.takeIf { shift }
            KeyEvent.KEYCODE_E -> FormatCommand.Code.takeIf { shift }
            KeyEvent.KEYCODE_X -> FormatCommand.Strikethrough.takeIf { shift }
            KeyEvent.KEYCODE_9 -> FormatCommand.TodoList.takeIf { shift }
            KeyEvent.KEYCODE_8 -> FormatCommand.BulletList.takeIf { shift }
            KeyEvent.KEYCODE_7 -> FormatCommand.NumberedList.takeIf { shift }
            KeyEvent.KEYCODE_RIGHT_BRACKET -> FormatCommand.Indent.takeIf { !shift }
            KeyEvent.KEYCODE_LEFT_BRACKET -> FormatCommand.Outdent.takeIf { !shift }
            KeyEvent.KEYCODE_APOSTROPHE -> FormatCommand.Quote.takeIf { shift }
            in KeyEvent.KEYCODE_1..KeyEvent.KEYCODE_3 -> FormatCommand.Heading(keyCode - KeyEvent.KEYCODE_0).takeIf { !shift }
            KeyEvent.KEYCODE_0 -> FormatCommand.Heading(0).takeIf { !shift }
            else -> null
        }
        val wantsAlt = command is FormatCommand.Heading
        return command?.takeIf { alt == wantsAlt }?.let { applyFormat(it) } ?: super.onKeyShortcut(keyCode, event)
    }

    private fun isCode(text: CharSequence, offset: Int): Boolean {
        var line = 0
        for (i in 0 until offset.coerceAtMost(text.length)) if (text[i] == '\n') line++
        return roles.getOrNull(line)?.let { it != FenceRole.NONE } ?: false
    }

    // MARK: Paste

    override fun onTextContextMenuItem(id: Int): Boolean =
        super.onTextContextMenuItem(if (id == android.R.id.paste) android.R.id.pasteAsPlainText else id)

    // MARK: Checkbox taps

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                boxDown = checkboxAt(event.x, event.y)
                if (boxDown >= 0) return true
            }
            MotionEvent.ACTION_UP -> if (boxDown >= 0) {
                val box = boxDown
                boxDown = -1
                if (checkboxAt(event.x, event.y) == box) toggleBox(box)
                return true
            }
            MotionEvent.ACTION_MOVE -> if (boxDown >= 0) return true
            MotionEvent.ACTION_CANCEL -> boxDown = -1
        }
        return super.onTouchEvent(event)
    }

    // Returns the text offset of the box's state character ("[ ]" -> the space), or -1.
    private fun checkboxAt(x: Float, y: Float): Int {
        val layout = layout ?: return -1
        val e = editableText ?: return -1
        val line = layout.getLineForVertical((y - totalPaddingTop + scrollY).toInt())
        val start = layout.getLineStart(line)
        val lx = x - totalPaddingLeft + scrollX
        for (g in styles.getSpans(start, start, ListGlyphSpan::class.java)) {
            if (g.kind < 3 || styles.getSpanStart(g) != start) continue
            if (lx < g.glyphLeft - t.dp(10f) || lx > g.margin) continue
            val prefix = styles.getSpans(start, start, PrefixSpan::class.java).firstOrNull() ?: continue
            val open = e.subSequence(start, styles.getSpanEnd(prefix)).indexOf('[')
            if (open >= 0) return start + open + 1
        }
        return -1
    }

    private fun toggleBox(at: Int) {
        val e = editableText ?: return
        val checked = e[at] == 'x' || e[at] == 'X'
        e.replace(at, at + 1, if (checked) " " else "x")
    }

    // MARK: Drawing

    // Rounded backgrounds behind tags, inline code and highlights; ShuinEditor's layout fragment on the Mac.
    override fun onDraw(canvas: Canvas) {
        val layout = layout
        if (layout != null && styles.length == length()) {
            val first = layout.getLineForVertical(max(0, scrollY - totalPaddingTop))
            val last = layout.getLineForVertical(scrollY + height)
            val from = layout.getLineStart(first)
            val to = layout.getLineEnd(last)
            canvas.save()
            canvas.translate(totalPaddingLeft.toFloat(), totalPaddingTop.toFloat())
            for (d in styles.getSpans(from, to, DecorSpan::class.java)) {
                val a = styles.getSpanStart(d)
                val b = styles.getSpanEnd(d)
                when (d.kind) {
                    DecorSpan.TAG -> drawRun(canvas, layout, a, b, t.capsuleFill, t.dp(6f), t.capsulePad, t.dp(3f), t.body)
                    DecorSpan.CODE -> drawRun(canvas, layout, a, b, t.inlineCodeFill, t.dp(5f), t.dp(3f), t.dp(2f), t.body * 0.88f)
                    DecorSpan.MARK -> drawRun(canvas, layout, a, b, t.highlightFill, t.dp(4f), t.dp(2f), t.dp(1f), t.body)
                }
            }
            canvas.restore()
        }
        super.onDraw(canvas)
    }

    private fun drawRun(
        c: Canvas, layout: Layout, a: Int, b: Int, color: Int, radius: Float, padX: Float, padY: Float, size: Float,
    ) {
        decorPaint.color = color
        decorPaint.textSize = size
        decorPaint.getFontMetrics(metrics)
        val la = layout.getLineForOffset(a)
        val lb = layout.getLineForOffset(max(a, b - 1))
        for (line in la..lb) {
            val lineEnd = layout.getLineEnd(line)
            val s = max(a, layout.getLineStart(line))
            val en = min(b, lineEnd)
            if (en <= s) continue
            // An offset at a soft wrap belongs to the next line, so a run ending there ends at the line's right edge.
            val x0 = layout.getPrimaryHorizontal(s)
            val x1 = if (en < lineEnd) layout.getPrimaryHorizontal(en) else layout.getLineRight(line)
            val baseline = layout.getLineBaseline(line).toFloat()
            decorRect.set(x0 - padX, baseline + metrics.ascent - padY, x1 + padX, baseline + metrics.descent + padY)
            c.drawRoundRect(decorRect, radius, radius, decorPaint)
        }
    }

    companion object {
        fun lineStarts(text: String): IntArray {
            var n = 1
            for (ch in text) if (ch == '\n') n++
            val out = IntArray(n)
            var k = 1
            for (i in text.indices) if (text[i] == '\n') out[k++] = i + 1
            return out
        }

        fun lineOf(starts: IntArray, offset: Int): Int {
            var lo = 0
            var hi = starts.size - 1
            while (lo < hi) {
                val mid = (lo + hi + 1) / 2
                if (starts[mid] <= offset) lo = mid else hi = mid - 1
            }
            return lo
        }
    }
}
