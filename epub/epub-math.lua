-- EPUB-only math fixes (used by format: epub in _quarto.yml).
--
-- The EPUB carries MathML, which pandoc generates at build time. Two things
-- in pandoc's MathML need adjusting before it is a faithful, valid copy of
-- the website's math:
--
-- 1. \tfrac and \dfrac come out as <mfrac displaystyle="...">. That is valid
--    MathML Core but not the MathML 3 that EPUB 3.3 requires (epubcheck
--    RSC-005). Move the attribute to a wrapping <mstyle>, which renders the
--    same and validates.
--
-- 2. LaTeX sets every cell of aligned/gathered in display style, but MathML
--    table cells default to text style, so a fraction in a multi-line
--    equation would shrink. Wrap each cell of an equation-layout table in
--    <mstyle displaystyle="true">. Tables inside fences (pmatrix and the
--    like) are real matrices and keep text style, as in LaTeX.
--
-- It also replaces the little math used in section titles with italic text,
-- because math in the EPUB's table of contents makes pandoc write an
-- invalid package file (epubcheck OPF-014).
--
-- The filter must run after Quarto's own filters, so that equation numbers
-- are already part of the math. The website and PDF are untouched.

-- Position just after the element that opens at `start` (`name` is its tag),
-- counting nested elements of the same name.
local function close_of(s, start, name)
  local depth, i = 0, start
  local open_pat, close_tag = "<" .. name .. "[%s>]", "</" .. name .. ">"
  while true do
    local o = s:find(open_pat, i)
    local c = s:find(close_tag, i, true)
    if not c then return nil end
    if o and o < c then
      depth = depth + 1
      i = o + 1
    else
      depth = depth - 1
      if depth == 0 then return c, c + #close_tag end
      i = c + 1
    end
  end
end

local function fix_mfrac(s)
  while true do
    local a, b, style = s:find('<mfrac displaystyle="(%a+)">')
    if not a then return s end
    local c, e = close_of(s, a, "mfrac")
    if not c then return s end
    s = s:sub(1, a - 1) .. '<mstyle displaystyle="' .. style .. '"><mfrac>'
      .. s:sub(b + 1, e - 1) .. "</mstyle>" .. s:sub(e)
  end
end

local function display_cells(s)
  local out, i = {}, 1
  -- Stack of open <mtable>s: true when the table is an equation layout.
  local tables = {}
  while true do
    local a, b, slash, name = s:find("<(/?)(m%a+)[^>]*>", i)
    if not a then break end
    out[#out + 1] = s:sub(i, b)
    i = b + 1
    if name == "mtable" and slash == "" then
      -- A matrix sits inside a fence: <mo ... form="prefix">(</mo><mtable>.
      local before = s:sub(math.max(1, a - 60), a - 1)
      local fenced = before:match('form="prefix"[^>]*>[^<]*</mo>%s*$') ~= nil
      tables[#tables + 1] = not fenced
    elseif name == "mtable" then
      tables[#tables] = nil
    elseif name == "mtd" and tables[#tables] then
      if slash == "" then
        out[#out + 1] = '<mstyle displaystyle="true">'
      else
        -- move "</mstyle>" in front of the "</mtd>" we just emitted
        out[#out] = out[#out]:sub(1, -(#"</mtd>" + 1)) .. "</mstyle></mtd>"
      end
    end
  end
  out[#out + 1] = s:sub(i)
  return table.concat(out)
end

local function to_mathml(el)
  local html = pandoc.write(pandoc.Pandoc({ pandoc.Plain({ el }) }), "html5",
    { html_math_method = "mathml" })
  html = html:gsub("%s+$", "")
  if not html:match("^<math") then return nil end   -- conversion failed
  return html
end

function Math(el)
  local needs_mfrac = el.text:find("\\[td]frac")
  local needs_cells = el.mathtype == "DisplayMath"
    and (el.text:find("\\begin{aligned}") or el.text:find("\\begin{gathered}"))
  if not (needs_mfrac or needs_cells) then return nil end
  local html = to_mathml(el)
  if not html then return nil end
  html = fix_mfrac(html)
  if needs_cells then html = display_cells(html) end
  return pandoc.RawInline("html", html)
end

-- Section titles: a lone letter or a power, set as italic text.
local function plain_math(m)
  local t = m.text:gsub("^%s+", ""):gsub("%s+$", "")
  local base, sup = t:match("^(%a)%^{?(%w+)}?$")
  if base then
    return { pandoc.Emph(pandoc.Str(base)), pandoc.Superscript(pandoc.Str(sup)) }
  end
  if t:match("^%a$") then
    return pandoc.Emph(pandoc.Str(t))
  end
end

function Header(h)
  h.content = h.content:walk({ Math = plain_math })
  return h
end

-- Headers first, so their math is never turned into raw MathML.
return {
  { Header = Header },
  { Math = Math },
}
