---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_select = raw.select
local raw_tonumber = raw.tonumber

local class = std.class

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_gsub = string.gsub
local string_lower = string.lower
local string_match = string.match
local string_gmatch = string.gmatch
local string_format = string.format
local string_byteRep = string.byteRep

local utf8 = std.utf8
local utf8_encode = utf8.encode

local table = std.table
local table_sort = table.sort
local table_concat = table.concat

local error = std.error
local tostring = std.tostring
local setmetatable = std.setmetatable

local DecodeError = std.DecodeError
local EncodeError = std.EncodeError


--- [SHARED AND MENU]
---
--- The HTML format, the markup language of web pages.
---
--- Parsing follows the [WHATWG HTML](https://html.spec.whatwg.org/multipage/parsing.html) tokenizer and tree construction:
--- it never fails, optional end tags, misnested formatting elements, tables and `svg`/`math` content are handled like in a browser.
---
--- Pages are built with `html.h` and written with `html.encode`, which escapes all text and refuses output that would parse differently.
---
--- ```lua
--- local h = html.h
---
--- local page = html.document( "Players",
---     h( "h1", nil, "Online players" ),
---     h( "ul", { class = "players" }, names ) -- arrays are appended, strings are always escaped
--- )
---
--- print( html.encode( page, true ) )
---
--- local document = html.parse( [[<ul id="list"><li>One<li class="active">Two</ul>]] )
--- print( document:querySelector( "#list > li.active" ):getText() ) -- Two
--- ```
---@class dreamwork.std.html
local html = {}
std.html = html

--- The default maximum nesting depth of elements, for both parsing and encoding.
local MAX_DEPTH = 512

--- The default maximum number of compiled selectors kept for reuse.
local SELECTOR_CACHE_SIZE = 256

---@param names string
---@return table<string, boolean>
local function name_set( names )
    local result = {}

    for name in string_gmatch( names, "%S+" ) do
        result[ name ] = true
    end

    return result
end

local void_elements = name_set( "area base basefont bgsound br col embed frame hr img input keygen link meta param source track wbr" )

-- content is not markup, `true` is escapable raw text (character references are decoded)
---@type table<string, boolean>
local raw_elements = {
    script = false,
    style = false,
    xmp = false,
    iframe = false,
    noembed = false,
    noframes = false,
    plaintext = false,
    textarea = true,
    title = true
}

-- whitespace is never collapsed, `script` and `style` are raw text anyway
local preformatted = name_set( "pre listing textarea plaintext" )

-- whitespace-only text is never content when whitespace is collapsed
local no_text = name_set( "html head table thead tbody tfoot tr colgroup ul ol dl select optgroup" )

-- elements written on one line by the pretty printer
local inline_elements = name_set( "a abbr b bdi bdo br button cite code data dfn em i img input kbd label mark q s samp small span strong sub sup time u var wbr" )

---@type integer[]
local html_space = {
    [ 0x09 ] = 1, -- \t
    [ 0x0A ] = 1, -- \n
    [ 0x0C ] = 1, -- \f
    [ 0x0D ] = 1, -- \r
    [ 0x20 ] = 1  -- space
}

--- [SHARED AND MENU]
---
--- A HTML node: an element, or the document itself with the name `#document`.
---
--- Children (text, elements and `html.raw` markup) are kept in the array part in document order, like `std.xml` elements,
--- so `#node` is the number of children and `node[ 1 ]` the first one.
---
---@class dreamwork.std.html.Node : dreamwork.std.Object
---@field __class dreamwork.std.html.NodeClass
---@field name string The tag name, lowercase for HTML elements, as written for `svg` and `math` content, `#document` for documents.
---@field attributes dreamwork.std.html.Attributes | nil The attributes in document order, or `nil` when there are none.
---@field parent dreamwork.std.html.Node | nil The parent node.
---@field doctype string | nil The DOCTYPE of a document, e.g. `html`.
---@field [integer] dreamwork.std.html.Child
local Node = class.base( "html.Node", false )

--- [SHARED AND MENU]
---
--- The HTML node class, `html.Node( name, attributes, ... )` works like `html.h`.
---
---@class dreamwork.std.html.NodeClass : dreamwork.std.html.Node, dreamwork.std.Class
---@field __base dreamwork.std.html.Node
---@overload fun( name: string, attributes: ( table | dreamwork.std.html.Child )?, ...: any ): dreamwork.std.html.Node
local NodeClass = class.create( Node )
html.Node = NodeClass

-- the metatable of `html.raw` markup
local Raw = {}

---@return string
function Raw:__tostring()
    return self.markup
end

--- [SHARED AND MENU]
---
--- Checks whether the value is a `html.Node`.
---
---@param value any
---@return boolean is_node
---@nodiscard
local function is_node( value )
    return debug_getmetatable( value ) == Node
end

NodeClass.is = is_node

--- [SHARED AND MENU]
---
--- Marks trusted markup that `html.encode` writes as is, e.g. a snippet from a template.
---
--- Never pass user input here, it is not escaped or checked.
---
---@param markup string The markup.
---@return dreamwork.std.html.Raw raw
---@nodiscard
function html.raw( markup )
    return setmetatable( { markup = markup }, Raw )
end

local decode_references
do

    -- the WHATWG named character references (generated from Python's `html.entities.html5`),
    -- `*` marks the legacy names that are also recognized without the `;`
    local data = [[
AElig*=C6 AMP*=26 Aacute*=C1 Abreve=102 Acirc*=C2 Acy=410 Afr=1D504 Agrave*=C0 Alpha=391 Amacr=100 And=2A53 Aogon=104
Aopf=1D538 ApplyFunction=2061 Aring*=C5 Ascr=1D49C Assign=2254 Atilde*=C3 Auml*=C4 Backslash=2216 Barv=2AE7 Barwed=2306
Bcy=411 Because=2235 Bernoullis=212C Beta=392 Bfr=1D505 Bopf=1D539 Breve=2D8 Bscr=212C Bumpeq=224E CHcy=427 COPY*=A9
Cacute=106 Cap=22D2 CapitalDifferentialD=2145 Cayleys=212D Ccaron=10C Ccedil*=C7 Ccirc=108 Cconint=2230 Cdot=10A
Cedilla=B8 CenterDot=B7 Cfr=212D Chi=3A7 CircleDot=2299 CircleMinus=2296 CirclePlus=2295 CircleTimes=2297
ClockwiseContourIntegral=2232 CloseCurlyDoubleQuote=201D CloseCurlyQuote=2019 Colon=2237 Colone=2A74 Congruent=2261
Conint=222F ContourIntegral=222E Copf=2102 Coproduct=2210 CounterClockwiseContourIntegral=2233 Cross=2A2F Cscr=1D49E
Cup=22D3 CupCap=224D DD=2145 DDotrahd=2911 DJcy=402 DScy=405 DZcy=40F Dagger=2021 Darr=21A1 Dashv=2AE4 Dcaron=10E
Dcy=414 Del=2207 Delta=394 Dfr=1D507 DiacriticalAcute=B4 DiacriticalDot=2D9 DiacriticalDoubleAcute=2DD
DiacriticalGrave=60 DiacriticalTilde=2DC Diamond=22C4 DifferentialD=2146 Dopf=1D53B Dot=A8 DotDot=20DC DotEqual=2250
DoubleContourIntegral=222F DoubleDot=A8 DoubleDownArrow=21D3 DoubleLeftArrow=21D0 DoubleLeftRightArrow=21D4
DoubleLeftTee=2AE4 DoubleLongLeftArrow=27F8 DoubleLongLeftRightArrow=27FA DoubleLongRightArrow=27F9
DoubleRightArrow=21D2 DoubleRightTee=22A8 DoubleUpArrow=21D1 DoubleUpDownArrow=21D5 DoubleVerticalBar=2225
DownArrow=2193 DownArrowBar=2913 DownArrowUpArrow=21F5 DownBreve=311 DownLeftRightVector=2950 DownLeftTeeVector=295E
DownLeftVector=21BD DownLeftVectorBar=2956 DownRightTeeVector=295F DownRightVector=21C1 DownRightVectorBar=2957
DownTee=22A4 DownTeeArrow=21A7 Downarrow=21D3 Dscr=1D49F Dstrok=110 ENG=14A ETH*=D0 Eacute*=C9 Ecaron=11A Ecirc*=CA
Ecy=42D Edot=116 Efr=1D508 Egrave*=C8 Element=2208 Emacr=112 EmptySmallSquare=25FB EmptyVerySmallSquare=25AB Eogon=118
Eopf=1D53C Epsilon=395 Equal=2A75 EqualTilde=2242 Equilibrium=21CC Escr=2130 Esim=2A73 Eta=397 Euml*=CB Exists=2203
ExponentialE=2147 Fcy=424 Ffr=1D509 FilledSmallSquare=25FC FilledVerySmallSquare=25AA Fopf=1D53D ForAll=2200
Fouriertrf=2131 Fscr=2131 GJcy=403 GT*=3E Gamma=393 Gammad=3DC Gbreve=11E Gcedil=122 Gcirc=11C Gcy=413 Gdot=120
Gfr=1D50A Gg=22D9 Gopf=1D53E GreaterEqual=2265 GreaterEqualLess=22DB GreaterFullEqual=2267 GreaterGreater=2AA2
GreaterLess=2277 GreaterSlantEqual=2A7E GreaterTilde=2273 Gscr=1D4A2 Gt=226B HARDcy=42A Hacek=2C7 Hat=5E Hcirc=124
Hfr=210C HilbertSpace=210B Hopf=210D HorizontalLine=2500 Hscr=210B Hstrok=126 HumpDownHump=224E HumpEqual=224F IEcy=415
IJlig=132 IOcy=401 Iacute*=CD Icirc*=CE Icy=418 Idot=130 Ifr=2111 Igrave*=CC Im=2111 Imacr=12A ImaginaryI=2148
Implies=21D2 Int=222C Integral=222B Intersection=22C2 InvisibleComma=2063 InvisibleTimes=2062 Iogon=12E Iopf=1D540
Iota=399 Iscr=2110 Itilde=128 Iukcy=406 Iuml*=CF Jcirc=134 Jcy=419 Jfr=1D50D Jopf=1D541 Jscr=1D4A5 Jsercy=408 Jukcy=404
KHcy=425 KJcy=40C Kappa=39A Kcedil=136 Kcy=41A Kfr=1D50E Kopf=1D542 Kscr=1D4A6 LJcy=409 LT*=3C Lacute=139 Lambda=39B
Lang=27EA Laplacetrf=2112 Larr=219E Lcaron=13D Lcedil=13B Lcy=41B LeftAngleBracket=27E8 LeftArrow=2190 LeftArrowBar=21E4
LeftArrowRightArrow=21C6 LeftCeiling=2308 LeftDoubleBracket=27E6 LeftDownTeeVector=2961 LeftDownVector=21C3
LeftDownVectorBar=2959 LeftFloor=230A LeftRightArrow=2194 LeftRightVector=294E LeftTee=22A3 LeftTeeArrow=21A4
LeftTeeVector=295A LeftTriangle=22B2 LeftTriangleBar=29CF LeftTriangleEqual=22B4 LeftUpDownVector=2951
LeftUpTeeVector=2960 LeftUpVector=21BF LeftUpVectorBar=2958 LeftVector=21BC LeftVectorBar=2952 Leftarrow=21D0
Leftrightarrow=21D4 LessEqualGreater=22DA LessFullEqual=2266 LessGreater=2276 LessLess=2AA1 LessSlantEqual=2A7D
LessTilde=2272 Lfr=1D50F Ll=22D8 Lleftarrow=21DA Lmidot=13F LongLeftArrow=27F5 LongLeftRightArrow=27F7
LongRightArrow=27F6 Longleftarrow=27F8 Longleftrightarrow=27FA Longrightarrow=27F9 Lopf=1D543 LowerLeftArrow=2199
LowerRightArrow=2198 Lscr=2112 Lsh=21B0 Lstrok=141 Lt=226A Map=2905 Mcy=41C MediumSpace=205F Mellintrf=2133 Mfr=1D510
MinusPlus=2213 Mopf=1D544 Mscr=2133 Mu=39C NJcy=40A Nacute=143 Ncaron=147 Ncedil=145 Ncy=41D NegativeMediumSpace=200B
NegativeThickSpace=200B NegativeThinSpace=200B NegativeVeryThinSpace=200B NestedGreaterGreater=226B NestedLessLess=226A
NewLine=A Nfr=1D511 NoBreak=2060 NonBreakingSpace=A0 Nopf=2115 Not=2AEC NotCongruent=2262 NotCupCap=226D
NotDoubleVerticalBar=2226 NotElement=2209 NotEqual=2260 NotEqualTilde=2242+338 NotExists=2204 NotGreater=226F
NotGreaterEqual=2271 NotGreaterFullEqual=2267+338 NotGreaterGreater=226B+338 NotGreaterLess=2279
NotGreaterSlantEqual=2A7E+338 NotGreaterTilde=2275 NotHumpDownHump=224E+338 NotHumpEqual=224F+338 NotLeftTriangle=22EA
NotLeftTriangleBar=29CF+338 NotLeftTriangleEqual=22EC NotLess=226E NotLessEqual=2270 NotLessGreater=2278
NotLessLess=226A+338 NotLessSlantEqual=2A7D+338 NotLessTilde=2274 NotNestedGreaterGreater=2AA2+338
NotNestedLessLess=2AA1+338 NotPrecedes=2280 NotPrecedesEqual=2AAF+338 NotPrecedesSlantEqual=22E0 NotReverseElement=220C
NotRightTriangle=22EB NotRightTriangleBar=29D0+338 NotRightTriangleEqual=22ED NotSquareSubset=228F+338
NotSquareSubsetEqual=22E2 NotSquareSuperset=2290+338 NotSquareSupersetEqual=22E3 NotSubset=2282+20D2 NotSubsetEqual=2288
NotSucceeds=2281 NotSucceedsEqual=2AB0+338 NotSucceedsSlantEqual=22E1 NotSucceedsTilde=227F+338 NotSuperset=2283+20D2
NotSupersetEqual=2289 NotTilde=2241 NotTildeEqual=2244 NotTildeFullEqual=2247 NotTildeTilde=2249 NotVerticalBar=2224
Nscr=1D4A9 Ntilde*=D1 Nu=39D OElig=152 Oacute*=D3 Ocirc*=D4 Ocy=41E Odblac=150 Ofr=1D512 Ograve*=D2 Omacr=14C Omega=3A9
Omicron=39F Oopf=1D546 OpenCurlyDoubleQuote=201C OpenCurlyQuote=2018 Or=2A54 Oscr=1D4AA Oslash*=D8 Otilde*=D5
Otimes=2A37 Ouml*=D6 OverBar=203E OverBrace=23DE OverBracket=23B4 OverParenthesis=23DC PartialD=2202 Pcy=41F Pfr=1D513
Phi=3A6 Pi=3A0 PlusMinus=B1 Poincareplane=210C Popf=2119 Pr=2ABB Precedes=227A PrecedesEqual=2AAF
PrecedesSlantEqual=227C PrecedesTilde=227E Prime=2033 Product=220F Proportion=2237 Proportional=221D Pscr=1D4AB Psi=3A8
QUOT*=22 Qfr=1D514 Qopf=211A Qscr=1D4AC RBarr=2910 REG*=AE Racute=154 Rang=27EB Rarr=21A0 Rarrtl=2916 Rcaron=158
Rcedil=156 Rcy=420 Re=211C ReverseElement=220B ReverseEquilibrium=21CB ReverseUpEquilibrium=296F Rfr=211C Rho=3A1
RightAngleBracket=27E9 RightArrow=2192 RightArrowBar=21E5 RightArrowLeftArrow=21C4 RightCeiling=2309
RightDoubleBracket=27E7 RightDownTeeVector=295D RightDownVector=21C2 RightDownVectorBar=2955 RightFloor=230B
RightTee=22A2 RightTeeArrow=21A6 RightTeeVector=295B RightTriangle=22B3 RightTriangleBar=29D0 RightTriangleEqual=22B5
RightUpDownVector=294F RightUpTeeVector=295C RightUpVector=21BE RightUpVectorBar=2954 RightVector=21C0
RightVectorBar=2953 Rightarrow=21D2 Ropf=211D RoundImplies=2970 Rrightarrow=21DB Rscr=211B Rsh=21B1 RuleDelayed=29F4
SHCHcy=429 SHcy=428 SOFTcy=42C Sacute=15A Sc=2ABC Scaron=160 Scedil=15E Scirc=15C Scy=421 Sfr=1D516 ShortDownArrow=2193
ShortLeftArrow=2190 ShortRightArrow=2192 ShortUpArrow=2191 Sigma=3A3 SmallCircle=2218 Sopf=1D54A Sqrt=221A Square=25A1
SquareIntersection=2293 SquareSubset=228F SquareSubsetEqual=2291 SquareSuperset=2290 SquareSupersetEqual=2292
SquareUnion=2294 Sscr=1D4AE Star=22C6 Sub=22D0 Subset=22D0 SubsetEqual=2286 Succeeds=227B SucceedsEqual=2AB0
SucceedsSlantEqual=227D SucceedsTilde=227F SuchThat=220B Sum=2211 Sup=22D1 Superset=2283 SupersetEqual=2287 Supset=22D1
THORN*=DE TRADE=2122 TSHcy=40B TScy=426 Tab=9 Tau=3A4 Tcaron=164 Tcedil=162 Tcy=422 Tfr=1D517 Therefore=2234 Theta=398
ThickSpace=205F+200A ThinSpace=2009 Tilde=223C TildeEqual=2243 TildeFullEqual=2245 TildeTilde=2248 Topf=1D54B
TripleDot=20DB Tscr=1D4AF Tstrok=166 Uacute*=DA Uarr=219F Uarrocir=2949 Ubrcy=40E Ubreve=16C Ucirc*=DB Ucy=423
Udblac=170 Ufr=1D518 Ugrave*=D9 Umacr=16A UnderBar=5F UnderBrace=23DF UnderBracket=23B5 UnderParenthesis=23DD Union=22C3
UnionPlus=228E Uogon=172 Uopf=1D54C UpArrow=2191 UpArrowBar=2912 UpArrowDownArrow=21C5 UpDownArrow=2195
UpEquilibrium=296E UpTee=22A5 UpTeeArrow=21A5 Uparrow=21D1 Updownarrow=21D5 UpperLeftArrow=2196 UpperRightArrow=2197
Upsi=3D2 Upsilon=3A5 Uring=16E Uscr=1D4B0 Utilde=168 Uuml*=DC VDash=22AB Vbar=2AEB Vcy=412 Vdash=22A9 Vdashl=2AE6
Vee=22C1 Verbar=2016 Vert=2016 VerticalBar=2223 VerticalLine=7C VerticalSeparator=2758 VerticalTilde=2240
VeryThinSpace=200A Vfr=1D519 Vopf=1D54D Vscr=1D4B1 Vvdash=22AA Wcirc=174 Wedge=22C0 Wfr=1D51A Wopf=1D54E Wscr=1D4B2
Xfr=1D51B Xi=39E Xopf=1D54F Xscr=1D4B3 YAcy=42F YIcy=407 YUcy=42E Yacute*=DD Ycirc=176 Ycy=42B Yfr=1D51C Yopf=1D550
Yscr=1D4B4 Yuml=178 ZHcy=416 Zacute=179 Zcaron=17D Zcy=417 Zdot=17B ZeroWidthSpace=200B Zeta=396 Zfr=2128 Zopf=2124
Zscr=1D4B5 aacute*=E1 abreve=103 ac=223E acE=223E+333 acd=223F acirc*=E2 acute*=B4 acy=430 aelig*=E6 af=2061 afr=1D51E
agrave*=E0 alefsym=2135 aleph=2135 alpha=3B1 amacr=101 amalg=2A3F amp*=26 and=2227 andand=2A55 andd=2A5C andslope=2A58
andv=2A5A ang=2220 ange=29A4 angle=2220 angmsd=2221 angmsdaa=29A8 angmsdab=29A9 angmsdac=29AA angmsdad=29AB
angmsdae=29AC angmsdaf=29AD angmsdag=29AE angmsdah=29AF angrt=221F angrtvb=22BE angrtvbd=299D angsph=2222 angst=C5
angzarr=237C aogon=105 aopf=1D552 ap=2248 apE=2A70 apacir=2A6F ape=224A apid=224B apos=27 approx=2248 approxeq=224A
aring*=E5 ascr=1D4B6 ast=2A asymp=2248 asympeq=224D atilde*=E3 auml*=E4 awconint=2233 awint=2A11 bNot=2AED backcong=224C
backepsilon=3F6 backprime=2035 backsim=223D backsimeq=22CD barvee=22BD barwed=2305 barwedge=2305 bbrk=23B5 bbrktbrk=23B6
bcong=224C bcy=431 bdquo=201E becaus=2235 because=2235 bemptyv=29B0 bepsi=3F6 bernou=212C beta=3B2 beth=2136
between=226C bfr=1D51F bigcap=22C2 bigcirc=25EF bigcup=22C3 bigodot=2A00 bigoplus=2A01 bigotimes=2A02 bigsqcup=2A06
bigstar=2605 bigtriangledown=25BD bigtriangleup=25B3 biguplus=2A04 bigvee=22C1 bigwedge=22C0 bkarow=290D
blacklozenge=29EB blacksquare=25AA blacktriangle=25B4 blacktriangledown=25BE blacktriangleleft=25C2
blacktriangleright=25B8 blank=2423 blk12=2592 blk14=2591 blk34=2593 block=2588 bne=3D+20E5 bnequiv=2261+20E5 bnot=2310
bopf=1D553 bot=22A5 bottom=22A5 bowtie=22C8 boxDL=2557 boxDR=2554 boxDl=2556 boxDr=2553 boxH=2550 boxHD=2566 boxHU=2569
boxHd=2564 boxHu=2567 boxUL=255D boxUR=255A boxUl=255C boxUr=2559 boxV=2551 boxVH=256C boxVL=2563 boxVR=2560 boxVh=256B
boxVl=2562 boxVr=255F boxbox=29C9 boxdL=2555 boxdR=2552 boxdl=2510 boxdr=250C boxh=2500 boxhD=2565 boxhU=2568 boxhd=252C
boxhu=2534 boxminus=229F boxplus=229E boxtimes=22A0 boxuL=255B boxuR=2558 boxul=2518 boxur=2514 boxv=2502 boxvH=256A
boxvL=2561 boxvR=255E boxvh=253C boxvl=2524 boxvr=251C bprime=2035 breve=2D8 brvbar*=A6 bscr=1D4B7 bsemi=204F bsim=223D
bsime=22CD bsol=5C bsolb=29C5 bsolhsub=27C8 bull=2022 bullet=2022 bump=224E bumpE=2AAE bumpe=224F bumpeq=224F cacute=107
cap=2229 capand=2A44 capbrcup=2A49 capcap=2A4B capcup=2A47 capdot=2A40 caps=2229+FE00 caret=2041 caron=2C7 ccaps=2A4D
ccaron=10D ccedil*=E7 ccirc=109 ccups=2A4C ccupssm=2A50 cdot=10B cedil*=B8 cemptyv=29B2 cent*=A2 centerdot=B7 cfr=1D520
chcy=447 check=2713 checkmark=2713 chi=3C7 cir=25CB cirE=29C3 circ=2C6 circeq=2257 circlearrowleft=21BA
circlearrowright=21BB circledR=AE circledS=24C8 circledast=229B circledcirc=229A circleddash=229D cire=2257
cirfnint=2A10 cirmid=2AEF cirscir=29C2 clubs=2663 clubsuit=2663 colon=3A colone=2254 coloneq=2254 comma=2C commat=40
comp=2201 compfn=2218 complement=2201 complexes=2102 cong=2245 congdot=2A6D conint=222E copf=1D554 coprod=2210 copy*=A9
copysr=2117 crarr=21B5 cross=2717 cscr=1D4B8 csub=2ACF csube=2AD1 csup=2AD0 csupe=2AD2 ctdot=22EF cudarrl=2938
cudarrr=2935 cuepr=22DE cuesc=22DF cularr=21B6 cularrp=293D cup=222A cupbrcap=2A48 cupcap=2A46 cupcup=2A4A cupdot=228D
cupor=2A45 cups=222A+FE00 curarr=21B7 curarrm=293C curlyeqprec=22DE curlyeqsucc=22DF curlyvee=22CE curlywedge=22CF
curren*=A4 curvearrowleft=21B6 curvearrowright=21B7 cuvee=22CE cuwed=22CF cwconint=2232 cwint=2231 cylcty=232D dArr=21D3
dHar=2965 dagger=2020 daleth=2138 darr=2193 dash=2010 dashv=22A3 dbkarow=290F dblac=2DD dcaron=10F dcy=434 dd=2146
ddagger=2021 ddarr=21CA ddotseq=2A77 deg*=B0 delta=3B4 demptyv=29B1 dfisht=297F dfr=1D521 dharl=21C3 dharr=21C2
diam=22C4 diamond=22C4 diamondsuit=2666 diams=2666 die=A8 digamma=3DD disin=22F2 div=F7 divide*=F7 divideontimes=22C7
divonx=22C7 djcy=452 dlcorn=231E dlcrop=230D dollar=24 dopf=1D555 dot=2D9 doteq=2250 doteqdot=2251 dotminus=2238
dotplus=2214 dotsquare=22A1 doublebarwedge=2306 downarrow=2193 downdownarrows=21CA downharpoonleft=21C3
downharpoonright=21C2 drbkarow=2910 drcorn=231F drcrop=230C dscr=1D4B9 dscy=455 dsol=29F6 dstrok=111 dtdot=22F1
dtri=25BF dtrif=25BE duarr=21F5 duhar=296F dwangle=29A6 dzcy=45F dzigrarr=27FF eDDot=2A77 eDot=2251 eacute*=E9
easter=2A6E ecaron=11B ecir=2256 ecirc*=EA ecolon=2255 ecy=44D edot=117 ee=2147 efDot=2252 efr=1D522 eg=2A9A egrave*=E8
egs=2A96 egsdot=2A98 el=2A99 elinters=23E7 ell=2113 els=2A95 elsdot=2A97 emacr=113 empty=2205 emptyset=2205 emptyv=2205
emsp=2003 emsp13=2004 emsp14=2005 eng=14B ensp=2002 eogon=119 eopf=1D556 epar=22D5 eparsl=29E3 eplus=2A71 epsi=3B5
epsilon=3B5 epsiv=3F5 eqcirc=2256 eqcolon=2255 eqsim=2242 eqslantgtr=2A96 eqslantless=2A95 equals=3D equest=225F
equiv=2261 equivDD=2A78 eqvparsl=29E5 erDot=2253 erarr=2971 escr=212F esdot=2250 esim=2242 eta=3B7 eth*=F0 euml*=EB
euro=20AC excl=21 exist=2203 expectation=2130 exponentiale=2147 fallingdotseq=2252 fcy=444 female=2640 ffilig=FB03
fflig=FB00 ffllig=FB04 ffr=1D523 filig=FB01 fjlig=66+6A flat=266D fllig=FB02 fltns=25B1 fnof=192 fopf=1D557 forall=2200
fork=22D4 forkv=2AD9 fpartint=2A0D frac12*=BD frac13=2153 frac14*=BC frac15=2155 frac16=2159 frac18=215B frac23=2154
frac25=2156 frac34*=BE frac35=2157 frac38=215C frac45=2158 frac56=215A frac58=215D frac78=215E frasl=2044 frown=2322
fscr=1D4BB gE=2267 gEl=2A8C gacute=1F5 gamma=3B3 gammad=3DD gap=2A86 gbreve=11F gcirc=11D gcy=433 gdot=121 ge=2265
gel=22DB geq=2265 geqq=2267 geqslant=2A7E ges=2A7E gescc=2AA9 gesdot=2A80 gesdoto=2A82 gesdotol=2A84 gesl=22DB+FE00
gesles=2A94 gfr=1D524 gg=226B ggg=22D9 gimel=2137 gjcy=453 gl=2277 glE=2A92 gla=2AA5 glj=2AA4 gnE=2269 gnap=2A8A
gnapprox=2A8A gne=2A88 gneq=2A88 gneqq=2269 gnsim=22E7 gopf=1D558 grave=60 gscr=210A gsim=2273 gsime=2A8E gsiml=2A90
gt*=3E gtcc=2AA7 gtcir=2A7A gtdot=22D7 gtlPar=2995 gtquest=2A7C gtrapprox=2A86 gtrarr=2978 gtrdot=22D7 gtreqless=22DB
gtreqqless=2A8C gtrless=2277 gtrsim=2273 gvertneqq=2269+FE00 gvnE=2269+FE00 hArr=21D4 hairsp=200A half=BD hamilt=210B
hardcy=44A harr=2194 harrcir=2948 harrw=21AD hbar=210F hcirc=125 hearts=2665 heartsuit=2665 hellip=2026 hercon=22B9
hfr=1D525 hksearow=2925 hkswarow=2926 hoarr=21FF homtht=223B hookleftarrow=21A9 hookrightarrow=21AA hopf=1D559
horbar=2015 hscr=1D4BD hslash=210F hstrok=127 hybull=2043 hyphen=2010 iacute*=ED ic=2063 icirc*=EE icy=438 iecy=435
iexcl*=A1 iff=21D4 ifr=1D526 igrave*=EC ii=2148 iiiint=2A0C iiint=222D iinfin=29DC iiota=2129 ijlig=133 imacr=12B
image=2111 imagline=2110 imagpart=2111 imath=131 imof=22B7 imped=1B5 in=2208 incare=2105 infin=221E infintie=29DD
inodot=131 int=222B intcal=22BA integers=2124 intercal=22BA intlarhk=2A17 intprod=2A3C iocy=451 iogon=12F iopf=1D55A
iota=3B9 iprod=2A3C iquest*=BF iscr=1D4BE isin=2208 isinE=22F9 isindot=22F5 isins=22F4 isinsv=22F3 isinv=2208 it=2062
itilde=129 iukcy=456 iuml*=EF jcirc=135 jcy=439 jfr=1D527 jmath=237 jopf=1D55B jscr=1D4BF jsercy=458 jukcy=454 kappa=3BA
kappav=3F0 kcedil=137 kcy=43A kfr=1D528 kgreen=138 khcy=445 kjcy=45C kopf=1D55C kscr=1D4C0 lAarr=21DA lArr=21D0
lAtail=291B lBarr=290E lE=2266 lEg=2A8B lHar=2962 lacute=13A laemptyv=29B4 lagran=2112 lambda=3BB lang=27E8 langd=2991
langle=27E8 lap=2A85 laquo*=AB larr=2190 larrb=21E4 larrbfs=291F larrfs=291D larrhk=21A9 larrlp=21AB larrpl=2939
larrsim=2973 larrtl=21A2 lat=2AAB latail=2919 late=2AAD lates=2AAD+FE00 lbarr=290C lbbrk=2772 lbrace=7B lbrack=5B
lbrke=298B lbrksld=298F lbrkslu=298D lcaron=13E lcedil=13C lceil=2308 lcub=7B lcy=43B ldca=2936 ldquo=201C ldquor=201E
ldrdhar=2967 ldrushar=294B ldsh=21B2 le=2264 leftarrow=2190 leftarrowtail=21A2 leftharpoondown=21BD leftharpoonup=21BC
leftleftarrows=21C7 leftrightarrow=2194 leftrightarrows=21C6 leftrightharpoons=21CB leftrightsquigarrow=21AD
leftthreetimes=22CB leg=22DA leq=2264 leqq=2266 leqslant=2A7D les=2A7D lescc=2AA8 lesdot=2A7F lesdoto=2A81 lesdotor=2A83
lesg=22DA+FE00 lesges=2A93 lessapprox=2A85 lessdot=22D6 lesseqgtr=22DA lesseqqgtr=2A8B lessgtr=2276 lesssim=2272
lfisht=297C lfloor=230A lfr=1D529 lg=2276 lgE=2A91 lhard=21BD lharu=21BC lharul=296A lhblk=2584 ljcy=459 ll=226A
llarr=21C7 llcorner=231E llhard=296B lltri=25FA lmidot=140 lmoust=23B0 lmoustache=23B0 lnE=2268 lnap=2A89 lnapprox=2A89
lne=2A87 lneq=2A87 lneqq=2268 lnsim=22E6 loang=27EC loarr=21FD lobrk=27E6 longleftarrow=27F5 longleftrightarrow=27F7
longmapsto=27FC longrightarrow=27F6 looparrowleft=21AB looparrowright=21AC lopar=2985 lopf=1D55D loplus=2A2D
lotimes=2A34 lowast=2217 lowbar=5F loz=25CA lozenge=25CA lozf=29EB lpar=28 lparlt=2993 lrarr=21C6 lrcorner=231F
lrhar=21CB lrhard=296D lrm=200E lrtri=22BF lsaquo=2039 lscr=1D4C1 lsh=21B0 lsim=2272 lsime=2A8D lsimg=2A8F lsqb=5B
lsquo=2018 lsquor=201A lstrok=142 lt*=3C ltcc=2AA6 ltcir=2A79 ltdot=22D6 lthree=22CB ltimes=22C9 ltlarr=2976
ltquest=2A7B ltrPar=2996 ltri=25C3 ltrie=22B4 ltrif=25C2 lurdshar=294A luruhar=2966 lvertneqq=2268+FE00 lvnE=2268+FE00
mDDot=223A macr*=AF male=2642 malt=2720 maltese=2720 map=21A6 mapsto=21A6 mapstodown=21A7 mapstoleft=21A4 mapstoup=21A5
marker=25AE mcomma=2A29 mcy=43C mdash=2014 measuredangle=2221 mfr=1D52A mho=2127 micro*=B5 mid=2223 midast=2A
midcir=2AF0 middot*=B7 minus=2212 minusb=229F minusd=2238 minusdu=2A2A mlcp=2ADB mldr=2026 mnplus=2213 models=22A7
mopf=1D55E mp=2213 mscr=1D4C2 mstpos=223E mu=3BC multimap=22B8 mumap=22B8 nGg=22D9+338 nGt=226B+20D2 nGtv=226B+338
nLeftarrow=21CD nLeftrightarrow=21CE nLl=22D8+338 nLt=226A+20D2 nLtv=226A+338 nRightarrow=21CF nVDash=22AF nVdash=22AE
nabla=2207 nacute=144 nang=2220+20D2 nap=2249 napE=2A70+338 napid=224B+338 napos=149 napprox=2249 natur=266E
natural=266E naturals=2115 nbsp*=A0 nbump=224E+338 nbumpe=224F+338 ncap=2A43 ncaron=148 ncedil=146 ncong=2247
ncongdot=2A6D+338 ncup=2A42 ncy=43D ndash=2013 ne=2260 neArr=21D7 nearhk=2924 nearr=2197 nearrow=2197 nedot=2250+338
nequiv=2262 nesear=2928 nesim=2242+338 nexist=2204 nexists=2204 nfr=1D52B ngE=2267+338 nge=2271 ngeq=2271 ngeqq=2267+338
ngeqslant=2A7E+338 nges=2A7E+338 ngsim=2275 ngt=226F ngtr=226F nhArr=21CE nharr=21AE nhpar=2AF2 ni=220B nis=22FC
nisd=22FA niv=220B njcy=45A nlArr=21CD nlE=2266+338 nlarr=219A nldr=2025 nle=2270 nleftarrow=219A nleftrightarrow=21AE
nleq=2270 nleqq=2266+338 nleqslant=2A7D+338 nles=2A7D+338 nless=226E nlsim=2274 nlt=226E nltri=22EA nltrie=22EC
nmid=2224 nopf=1D55F not*=AC notin=2209 notinE=22F9+338 notindot=22F5+338 notinva=2209 notinvb=22F7 notinvc=22F6
notni=220C notniva=220C notnivb=22FE notnivc=22FD npar=2226 nparallel=2226 nparsl=2AFD+20E5 npart=2202+338 npolint=2A14
npr=2280 nprcue=22E0 npre=2AAF+338 nprec=2280 npreceq=2AAF+338 nrArr=21CF nrarr=219B nrarrc=2933+338 nrarrw=219D+338
nrightarrow=219B nrtri=22EB nrtrie=22ED nsc=2281 nsccue=22E1 nsce=2AB0+338 nscr=1D4C3 nshortmid=2224 nshortparallel=2226
nsim=2241 nsime=2244 nsimeq=2244 nsmid=2224 nspar=2226 nsqsube=22E2 nsqsupe=22E3 nsub=2284 nsubE=2AC5+338 nsube=2288
nsubset=2282+20D2 nsubseteq=2288 nsubseteqq=2AC5+338 nsucc=2281 nsucceq=2AB0+338 nsup=2285 nsupE=2AC6+338 nsupe=2289
nsupset=2283+20D2 nsupseteq=2289 nsupseteqq=2AC6+338 ntgl=2279 ntilde*=F1 ntlg=2278 ntriangleleft=22EA
ntrianglelefteq=22EC ntriangleright=22EB ntrianglerighteq=22ED nu=3BD num=23 numero=2116 numsp=2007 nvDash=22AD
nvHarr=2904 nvap=224D+20D2 nvdash=22AC nvge=2265+20D2 nvgt=3E+20D2 nvinfin=29DE nvlArr=2902 nvle=2264+20D2 nvlt=3C+20D2
nvltrie=22B4+20D2 nvrArr=2903 nvrtrie=22B5+20D2 nvsim=223C+20D2 nwArr=21D6 nwarhk=2923 nwarr=2196 nwarrow=2196
nwnear=2927 oS=24C8 oacute*=F3 oast=229B ocir=229A ocirc*=F4 ocy=43E odash=229D odblac=151 odiv=2A38 odot=2299
odsold=29BC oelig=153 ofcir=29BF ofr=1D52C ogon=2DB ograve*=F2 ogt=29C1 ohbar=29B5 ohm=3A9 oint=222E olarr=21BA
olcir=29BE olcross=29BB oline=203E olt=29C0 omacr=14D omega=3C9 omicron=3BF omid=29B6 ominus=2296 oopf=1D560 opar=29B7
operp=29B9 oplus=2295 or=2228 orarr=21BB ord=2A5D order=2134 orderof=2134 ordf*=AA ordm*=BA origof=22B6 oror=2A56
orslope=2A57 orv=2A5B oscr=2134 oslash*=F8 osol=2298 otilde*=F5 otimes=2297 otimesas=2A36 ouml*=F6 ovbar=233D par=2225
para*=B6 parallel=2225 parsim=2AF3 parsl=2AFD part=2202 pcy=43F percnt=25 period=2E permil=2030 perp=22A5 pertenk=2031
pfr=1D52D phi=3C6 phiv=3D5 phmmat=2133 phone=260E pi=3C0 pitchfork=22D4 piv=3D6 planck=210F planckh=210E plankv=210F
plus=2B plusacir=2A23 plusb=229E pluscir=2A22 plusdo=2214 plusdu=2A25 pluse=2A72 plusmn*=B1 plussim=2A26 plustwo=2A27
pm=B1 pointint=2A15 popf=1D561 pound*=A3 pr=227A prE=2AB3 prap=2AB7 prcue=227C pre=2AAF prec=227A precapprox=2AB7
preccurlyeq=227C preceq=2AAF precnapprox=2AB9 precneqq=2AB5 precnsim=22E8 precsim=227E prime=2032 primes=2119 prnE=2AB5
prnap=2AB9 prnsim=22E8 prod=220F profalar=232E profline=2312 profsurf=2313 prop=221D propto=221D prsim=227E prurel=22B0
pscr=1D4C5 psi=3C8 puncsp=2008 qfr=1D52E qint=2A0C qopf=1D562 qprime=2057 qscr=1D4C6 quaternions=210D quatint=2A16
quest=3F questeq=225F quot*=22 rAarr=21DB rArr=21D2 rAtail=291C rBarr=290F rHar=2964 race=223D+331 racute=155 radic=221A
raemptyv=29B3 rang=27E9 rangd=2992 range=29A5 rangle=27E9 raquo*=BB rarr=2192 rarrap=2975 rarrb=21E5 rarrbfs=2920
rarrc=2933 rarrfs=291E rarrhk=21AA rarrlp=21AC rarrpl=2945 rarrsim=2974 rarrtl=21A3 rarrw=219D ratail=291A ratio=2236
rationals=211A rbarr=290D rbbrk=2773 rbrace=7D rbrack=5D rbrke=298C rbrksld=298E rbrkslu=2990 rcaron=159 rcedil=157
rceil=2309 rcub=7D rcy=440 rdca=2937 rdldhar=2969 rdquo=201D rdquor=201D rdsh=21B3 real=211C realine=211B realpart=211C
reals=211D rect=25AD reg*=AE rfisht=297D rfloor=230B rfr=1D52F rhard=21C1 rharu=21C0 rharul=296C rho=3C1 rhov=3F1
rightarrow=2192 rightarrowtail=21A3 rightharpoondown=21C1 rightharpoonup=21C0 rightleftarrows=21C4
rightleftharpoons=21CC rightrightarrows=21C9 rightsquigarrow=219D rightthreetimes=22CC ring=2DA risingdotseq=2253
rlarr=21C4 rlhar=21CC rlm=200F rmoust=23B1 rmoustache=23B1 rnmid=2AEE roang=27ED roarr=21FE robrk=27E7 ropar=2986
ropf=1D563 roplus=2A2E rotimes=2A35 rpar=29 rpargt=2994 rppolint=2A12 rrarr=21C9 rsaquo=203A rscr=1D4C7 rsh=21B1 rsqb=5D
rsquo=2019 rsquor=2019 rthree=22CC rtimes=22CA rtri=25B9 rtrie=22B5 rtrif=25B8 rtriltri=29CE ruluhar=2968 rx=211E
sacute=15B sbquo=201A sc=227B scE=2AB4 scap=2AB8 scaron=161 sccue=227D sce=2AB0 scedil=15F scirc=15D scnE=2AB6
scnap=2ABA scnsim=22E9 scpolint=2A13 scsim=227F scy=441 sdot=22C5 sdotb=22A1 sdote=2A66 seArr=21D8 searhk=2925
searr=2198 searrow=2198 sect*=A7 semi=3B seswar=2929 setminus=2216 setmn=2216 sext=2736 sfr=1D530 sfrown=2322 sharp=266F
shchcy=449 shcy=448 shortmid=2223 shortparallel=2225 shy*=AD sigma=3C3 sigmaf=3C2 sigmav=3C2 sim=223C simdot=2A6A
sime=2243 simeq=2243 simg=2A9E simgE=2AA0 siml=2A9D simlE=2A9F simne=2246 simplus=2A24 simrarr=2972 slarr=2190
smallsetminus=2216 smashp=2A33 smeparsl=29E4 smid=2223 smile=2323 smt=2AAA smte=2AAC smtes=2AAC+FE00 softcy=44C sol=2F
solb=29C4 solbar=233F sopf=1D564 spades=2660 spadesuit=2660 spar=2225 sqcap=2293 sqcaps=2293+FE00 sqcup=2294
sqcups=2294+FE00 sqsub=228F sqsube=2291 sqsubset=228F sqsubseteq=2291 sqsup=2290 sqsupe=2292 sqsupset=2290
sqsupseteq=2292 squ=25A1 square=25A1 squarf=25AA squf=25AA srarr=2192 sscr=1D4C8 ssetmn=2216 ssmile=2323 sstarf=22C6
star=2606 starf=2605 straightepsilon=3F5 straightphi=3D5 strns=AF sub=2282 subE=2AC5 subdot=2ABD sube=2286 subedot=2AC3
submult=2AC1 subnE=2ACB subne=228A subplus=2ABF subrarr=2979 subset=2282 subseteq=2286 subseteqq=2AC5 subsetneq=228A
subsetneqq=2ACB subsim=2AC7 subsub=2AD5 subsup=2AD3 succ=227B succapprox=2AB8 succcurlyeq=227D succeq=2AB0
succnapprox=2ABA succneqq=2AB6 succnsim=22E9 succsim=227F sum=2211 sung=266A sup=2283 sup1*=B9 sup2*=B2 sup3*=B3
supE=2AC6 supdot=2ABE supdsub=2AD8 supe=2287 supedot=2AC4 suphsol=27C9 suphsub=2AD7 suplarr=297B supmult=2AC2 supnE=2ACC
supne=228B supplus=2AC0 supset=2283 supseteq=2287 supseteqq=2AC6 supsetneq=228B supsetneqq=2ACC supsim=2AC8 supsub=2AD4
supsup=2AD6 swArr=21D9 swarhk=2926 swarr=2199 swarrow=2199 swnwar=292A szlig*=DF target=2316 tau=3C4 tbrk=23B4
tcaron=165 tcedil=163 tcy=442 tdot=20DB telrec=2315 tfr=1D531 there4=2234 therefore=2234 theta=3B8 thetasym=3D1
thetav=3D1 thickapprox=2248 thicksim=223C thinsp=2009 thkap=2248 thksim=223C thorn*=FE tilde=2DC times*=D7 timesb=22A0
timesbar=2A31 timesd=2A30 tint=222D toea=2928 top=22A4 topbot=2336 topcir=2AF1 topf=1D565 topfork=2ADA tosa=2929
tprime=2034 trade=2122 triangle=25B5 triangledown=25BF triangleleft=25C3 trianglelefteq=22B4 triangleq=225C
triangleright=25B9 trianglerighteq=22B5 tridot=25EC trie=225C triminus=2A3A triplus=2A39 trisb=29CD tritime=2A3B
trpezium=23E2 tscr=1D4C9 tscy=446 tshcy=45B tstrok=167 twixt=226C twoheadleftarrow=219E twoheadrightarrow=21A0 uArr=21D1
uHar=2963 uacute*=FA uarr=2191 ubrcy=45E ubreve=16D ucirc*=FB ucy=443 udarr=21C5 udblac=171 udhar=296E ufisht=297E
ufr=1D532 ugrave*=F9 uharl=21BF uharr=21BE uhblk=2580 ulcorn=231C ulcorner=231C ulcrop=230F ultri=25F8 umacr=16B uml*=A8
uogon=173 uopf=1D566 uparrow=2191 updownarrow=2195 upharpoonleft=21BF upharpoonright=21BE uplus=228E upsi=3C5 upsih=3D2
upsilon=3C5 upuparrows=21C8 urcorn=231D urcorner=231D urcrop=230E uring=16F urtri=25F9 uscr=1D4CA utdot=22F0 utilde=169
utri=25B5 utrif=25B4 uuarr=21C8 uuml*=FC uwangle=29A7 vArr=21D5 vBar=2AE8 vBarv=2AE9 vDash=22A8 vangrt=299C
varepsilon=3F5 varkappa=3F0 varnothing=2205 varphi=3D5 varpi=3D6 varpropto=221D varr=2195 varrho=3F1 varsigma=3C2
varsubsetneq=228A+FE00 varsubsetneqq=2ACB+FE00 varsupsetneq=228B+FE00 varsupsetneqq=2ACC+FE00 vartheta=3D1
vartriangleleft=22B2 vartriangleright=22B3 vcy=432 vdash=22A2 vee=2228 veebar=22BB veeeq=225A vellip=22EE verbar=7C
vert=7C vfr=1D533 vltri=22B2 vnsub=2282+20D2 vnsup=2283+20D2 vopf=1D567 vprop=221D vrtri=22B3 vscr=1D4CB
vsubnE=2ACB+FE00 vsubne=228A+FE00 vsupnE=2ACC+FE00 vsupne=228B+FE00 vzigzag=299A wcirc=175 wedbar=2A5F wedge=2227
wedgeq=2259 weierp=2118 wfr=1D534 wopf=1D568 wp=2118 wr=2240 wreath=2240 wscr=1D4CC xcap=22C2 xcirc=25EF xcup=22C3
xdtri=25BD xfr=1D535 xhArr=27FA xharr=27F7 xi=3BE xlArr=27F8 xlarr=27F5 xmap=27FC xnis=22FB xodot=2A00 xopf=1D569
xoplus=2A01 xotime=2A02 xrArr=27F9 xrarr=27F6 xscr=1D4CD xsqcup=2A06 xuplus=2A04 xutri=25B3 xvee=22C1 xwedge=22C0
yacute*=FD yacy=44F ycirc=177 ycy=44B yen*=A5 yfr=1D536 yicy=457 yopf=1D56A yscr=1D4CE yucy=44E yuml*=FF zacute=17A
zcaron=17E zcy=437 zdot=17C zeetrf=2128 zeta=3B6 zfr=1D537 zhcy=436 zigrarr=21DD zopf=1D56B zscr=1D4CF zwj=200D
zwnj=200C
]]

    ---@type table<string, string>
    local entities = {}

    ---@type table<string, string>
    local legacy = {}

    for name, flag, first, second in string_gmatch( data, "(%w+)(%*?)=(%x+)%+?(%x*)" ) do
        local value = utf8_encode( raw_tonumber( first, 16 ) or 0xFFFD )

        if second ~= "" then
            value = value .. utf8_encode( raw_tonumber( second, 16 ) or 0xFFFD )
        end

        entities[ name ] = value

        if flag ~= "" then
            legacy[ name ] = value
        end
    end

    -- numeric references to C1 controls mean windows-1252 characters
    ---@type table<integer, integer>
    local windows_1252 = {
        [ 0x80 ] = 0x20AC,
        [ 0x82 ] = 0x201A,
        [ 0x83 ] = 0x0192,
        [ 0x84 ] = 0x201E,
        [ 0x85 ] = 0x2026,
        [ 0x86 ] = 0x2020,
        [ 0x87 ] = 0x2021,
        [ 0x88 ] = 0x02C6,
        [ 0x89 ] = 0x2030,
        [ 0x8A ] = 0x0160,
        [ 0x8B ] = 0x2039,
        [ 0x8C ] = 0x0152,
        [ 0x8E ] = 0x017D,
        [ 0x91 ] = 0x2018,
        [ 0x92 ] = 0x2019,
        [ 0x93 ] = 0x201C,
        [ 0x94 ] = 0x201D,
        [ 0x95 ] = 0x2022,
        [ 0x96 ] = 0x2013,
        [ 0x97 ] = 0x2014,
        [ 0x98 ] = 0x02DC,
        [ 0x99 ] = 0x2122,
        [ 0x9A ] = 0x0161,
        [ 0x9B ] = 0x203A,
        [ 0x9C ] = 0x0153,
        [ 0x9E ] = 0x017E,
        [ 0x9F ] = 0x0178
    }

    ---@param code_point integer
    ---@return string
    local function numeric_reference( code_point )
        if code_point == 0 or code_point > 0x10FFFF or (code_point >= 0xD800 and code_point <= 0xDFFF) then
            return "\239\191\189" -- U+FFFD
        end

        if code_point >= 0x80 and code_point <= 0x9F then
            code_point = windows_1252[ code_point ] or code_point
        end

        return utf8_encode( code_point )
    end

    ---@param uint8 integer | nil
    ---@return boolean
    local function is_alphanumeric( uint8 )
        return uint8 ~= nil and ((uint8 >= 0x30 and uint8 <= 0x39) or (uint8 >= 0x41 and uint8 <= 0x5A) or (uint8 >= 0x61 and uint8 <= 0x7A))
    end

    --- Decodes named and numeric character references like a browser, unknown ones are kept as is.
    ---
    ---@param str string
    ---@param in_attribute boolean Whether the text is an attribute value, legacy names before `=` or alphanumerics are kept there.
    ---@return string
    function decode_references( str, in_attribute )
        local ampersand = string_find( str, "&", 1, true )
        if ampersand == nil then
            return str
        end

        local buffer, count, last = {}, 0, 1

        ::reference_loop::

        ---@type string | nil
        local replacement

        local reference_end = 0

        local uint8 = string_byte( str, ampersand + 1 )
        if uint8 == 0x23 --[[ # ]] then
            local base, digits_start = 10, ampersand + 2

            local marker = string_byte( str, digits_start )
            if marker == 0x78 --[[ x ]] or marker == 0x58 --[[ X ]] then
                base, digits_start = 16, digits_start + 1
            end

            local _, digits_end = string_find( str, base == 16 and "^%x+" or "^%d+", digits_start )
            if digits_end ~= nil then
                local _, zeros_end = string_find( str, "^0*", digits_start )

                local code_point = 0
                if digits_end - zeros_end > 8 then
                    code_point = 0x110000
                elseif digits_end > zeros_end then
                    code_point = raw_tonumber( string_sub( str, zeros_end + 1, digits_end ), base ) or 0x110000
                end

                replacement = numeric_reference( code_point )
                reference_end = digits_end

                if string_byte( str, digits_end + 1 ) == 0x3B --[[ ; ]] then
                    reference_end = digits_end + 1
                end
            end
        elseif is_alphanumeric( uint8 ) then
            local _, name_end = string_find( str, "^%w+", ampersand + 1 )
            ---@cast name_end integer

            if string_byte( str, name_end + 1 ) == 0x3B --[[ ; ]] then
                replacement = entities[ string_sub( str, ampersand + 1, name_end ) ]
                reference_end = name_end + 1
            end

            if replacement == nil then
                -- the longest legacy name at the start, `&copy2024` is `©2024`
                local length = name_end - ampersand
                if length > 6 then
                    length = 6
                end

                for name_length = length, 2, -1 do
                    local value = legacy[ string_sub( str, ampersand + 1, ampersand + name_length ) ]
                    if value ~= nil then
                        local next_uint8 = string_byte( str, ampersand + name_length + 1 )

                        if not (in_attribute and (next_uint8 == 0x3D --[[ = ]] or is_alphanumeric( next_uint8 ))) then
                            replacement, reference_end = value, ampersand + name_length
                        end

                        break
                    end
                end
            end
        end

        if replacement == nil then
            ampersand = string_find( str, "&", ampersand + 1, true )
        else
            if ampersand > last then
                count = count + 1
                buffer[ count ] = string_sub( str, last, ampersand - 1 )
            end

            count = count + 1
            buffer[ count ] = replacement

            last = reference_end + 1
            ampersand = string_find( str, "&", last, true )
        end

        if ampersand ~= nil then
            goto reference_loop
        end

        if count == 0 then
            return str
        end

        if last <= #str then
            count = count + 1
            buffer[ count ] = string_sub( str, last )
        end

        return table_concat( buffer, "", 1, count )
    end

end

---@type table<string, string>
local escapes = {
    [ "&" ] = "&amp;",
    [ "<" ] = "&lt;",
    [ ">" ] = "&gt;",
    [ "\"" ] = "&quot;"
}

--- Escapes text content, `&`, `<`, `>` and no-break spaces.
---
---@param str string
---@return string
local function escape_text( str )
    if string_find( str, "&", 1, true ) == nil and string_find( str, "<", 1, true ) == nil and
        string_find( str, ">", 1, true ) == nil and string_find( str, "\194\160", 1, true ) == nil then
        return str
    end

    str = string_gsub( str, "[&<>]", escapes )
    return (string_gsub( str, "\194\160", "&nbsp;" ))
end

--- Escapes a double-quoted attribute value, `&`, `"`, `<`, `>` and no-break spaces.
---
---@param str string
---@return string
local function escape_attribute( str )
    if string_find( str, "&", 1, true ) == nil and string_find( str, "\"", 1, true ) == nil and
        string_find( str, "<", 1, true ) == nil and string_find( str, ">", 1, true ) == nil and
        string_find( str, "\194\160", 1, true ) == nil then
        return str
    end

    str = string_gsub( str, "[&<>\"]", escapes )
    return (string_gsub( str, "\194\160", "&nbsp;" ))
end

--- [SHARED AND MENU]
---
--- Escapes the string for HTML text, or for a double-quoted attribute value.
---
---@param str string The string to escape.
---@param is_attribute boolean? Whether the string is an attribute value, defaults to `false`.
---@return string escaped The escaped string.
---@nodiscard
function html.escape( str, is_attribute )
    if is_attribute then
        return escape_attribute( str )
    end

    return escape_text( str )
end

--- Converts a builder attribute value: `true` is a boolean attribute, arrays are joined with spaces (class lists).
---
---@param value any
---@return string | nil value `nil` for an empty list, so the attribute is left out.
local function attribute_value( value )
    if value == true then
        return ""
    end

    local value_type = raw_type( value )
    if value_type == "string" then
        return value
    end

    if value_type == "table" and debug_getmetatable( value ) == nil then
        local parts, count = {}, 0

        for i = 1, #value, 1 do
            local part = value[ i ]
            if part ~= nil and part ~= false then
                count = count + 1
                parts[ count ] = tostring( part )
            end
        end

        if count == 0 then
            return nil
        end

        return table_concat( parts, " ", 1, count )
    end

    return tostring( value )
end

--- Creates ordered attributes from a builder table, listed names first, then the other names sorted.
---
---@param input table
---@return dreamwork.std.html.Attributes | nil
local function create_attributes( input )
    local attributes, count = {}, 0

    for i = 1, #input, 1 do
        local name = input[ i ]

        local value = input[ name ]
        if value ~= nil and value ~= false and attributes[ name ] == nil then
            value = attribute_value( value )
            if value ~= nil then
                count = count + 1
                attributes[ count ] = name
                attributes[ name ] = value
            end
        end
    end

    ---@type string[] | nil
    local unlisted
    local unlisted_count = 0

    for name, value in raw_pairs( input ) do
        if raw_type( name ) == "string" and value ~= false and attributes[ name ] == nil then
            unlisted_count = unlisted_count + 1

            if unlisted == nil then
                unlisted = { name }
            else
                unlisted[ unlisted_count ] = name
            end
        end
    end

    if unlisted ~= nil then
        if unlisted_count ~= 1 then
            table_sort( unlisted )
        end

        for i = 1, unlisted_count, 1 do
            local name = unlisted[ i ]
            local value = attribute_value( input[ name ] )
            if value ~= nil then
                count = count + 1
                attributes[ count ] = name
                attributes[ name ] = value
            end
        end
    end

    if count == 0 then
        return nil
    end

    return attributes
end

--- Removes the node from the children of its parent.
---
---@param node dreamwork.std.html.Node
local function detach( node )
    local parent = node.parent
    if parent == nil then
        return
    end

    node.parent = nil

    local length = #parent

    for i = length, 1, -1 do
        if parent[ i ] == node then
            for j = i, length - 1, 1 do
                parent[ j ] = parent[ j + 1 ]
            end

            parent[ length ] = nil
            return
        end
    end
end

--- Raises an error when the node can not become a child of the parent.
---
---@param parent dreamwork.std.html.Node
---@param node dreamwork.std.html.Node
local function check_insert( parent, node )
    if node.name == "#document" then
        error( "a document can not be a child of a node", 4 )
    end

    ---@type dreamwork.std.html.Node | nil
    local ancestor = parent

    while ancestor ~= nil do
        if ancestor == node then
            error( "a node can not be a child of itself or of its descendants", 4 )
        end

        ancestor = ancestor.parent
    end
end

--- Appends a builder value: text is merged, `nil` and booleans are skipped, plain arrays are appended item by item.
---
---@param node dreamwork.std.html.Node
---@param value any
local function append_value( node, value )
    local value_type = raw_type( value )

    if value_type == "string" then
        if value ~= "" then
            local length = #node

            local last = node[ length ]
            if raw_type( last ) == "string" then
                node[ length ] = last .. value
            else
                node[ length + 1 ] = value
            end
        end
    elseif value == nil or value_type == "boolean" then
        return
    elseif value_type == "table" then
        local metatable = debug_getmetatable( value )

        if metatable == Node then
            ---@cast value dreamwork.std.html.Node
            check_insert( node, value )
            detach( value )

            value.parent = node
            node[ #node + 1 ] = value
        elseif metatable == Raw then
            node[ #node + 1 ] = value
        elseif metatable == nil then
            for i = 1, #value, 1 do
                append_value( node, value[ i ] )
            end
        else
            append_value( node, tostring( value ) )
        end
    else
        append_value( node, tostring( value ) )
    end
end

--- Fills a new node like `html.h` does.
---
---@param node dreamwork.std.html.Node
---@param name string
---@param attributes any
---@param ... any
local function fill( node, name, attributes, ... )
    node.name = name

    if attributes ~= nil then
        if raw_type( attributes ) == "table" and debug_getmetatable( attributes ) == nil then
            node.attributes = create_attributes( attributes )
        else
            append_value( node, attributes )
        end
    end

    local values = { ... }

    for i = 1, raw_select( "#", ... ), 1 do
        append_value( node, values[ i ] )
    end
end

---@param name string
---@param attributes ( table | dreamwork.std.html.Child )?
---@param ... any
---@protected
function Node:__init( name, attributes, ... )
    fill( self, name, attributes, ... )
end

--- [SHARED AND MENU]
---
--- Creates an element, the page builder.
---
--- Attributes are a plain table: `true` makes a boolean attribute, `false` and `nil` leave it out, arrays are joined with spaces (`class = { "a", "b" }`).
--- Names listed in the array part keep that order (`{ "type", "name", type = "text", name = "q" }`), the others are sorted.
---
--- Children are text (always escaped), nodes, `html.raw` markup, numbers and plain arrays of children; `nil`, `false` and `true` are skipped,
--- so `is_admin and h( "a", ... )` works. Pass `nil` attributes before a children array, a plain table there is attributes.
---
--- ```lua
--- local h = html.h
---
--- local list = h( "ul", { id = "list" },
---     h( "li", nil, "One" ),
---     h( "li", { class = { "item", active and "active" } }, "Two" ),
---     items -- { h( "li", nil, "Three" ), ... }
--- )
---
--- print( list ) -- <ul id="list"><li>One</li><li class="item active">Two</li>...</ul>
--- ```
---
---@param name string The tag name.
---@param attributes ( table | dreamwork.std.html.Child )? The attributes, or the first child when it is not a plain table.
---@param ... any The children.
---@return dreamwork.std.html.Node element The new element.
---@nodiscard
function html.h( name, attributes, ... )
    ---@type dreamwork.std.html.Node
    ---@diagnostic disable-next-line: missing-fields
    local node = setmetatable( {}, Node )
    fill( node, name, attributes, ... )
    return node
end

--- [SHARED AND MENU]
---
--- Creates a HTML5 document: `<!DOCTYPE html>`, `html`, `head` with the UTF-8 charset and the title, and `body` with the given children.
---
---@param title string? The title of the document.
---@param ... any The children of `body`, see `html.h`.
---@return dreamwork.std.html.Node document The document node.
---@nodiscard
function html.document( title, ... )
    local h = html.h

    local head = h( "head", nil, h( "meta", { charset = "utf-8" } --[[@as dreamwork.std.html.Attributes]] ) )
    if title ~= nil then
        append_value( head, h( "title", nil, title ) )
    end

    ---@type dreamwork.std.html.Node
    ---@diagnostic disable-next-line: missing-fields
    local document = setmetatable( { name = "#document", doctype = "html" }, Node )
    append_value( document, h( "html", nil, head, h( "body", nil, ... ) ) )

    return document
end

--- Returns the namespace the children of the node are in, `svg`, `math` or `nil` for HTML.
---
---@param node dreamwork.std.html.Node | nil
---@return "svg" | "math" | nil
local function namespace_of( node )
    while node ~= nil do
        local name = node.name
        if name == "svg" or name == "math" then
            return name
        elseif name == "foreignObject" or name == "#document" then
            return nil
        end

        node = node.parent
    end

    return nil
end

--- [SHARED AND MENU]
---
--- Checks whether the node is a void element, which has no end tag and no children, like `br` or `img`.
---
---@return boolean is_void
---@nodiscard
function Node:isVoid()
    return void_elements[ self.name ] == true
end

--- [SHARED AND MENU]
---
--- Checks whether the node is a document.
---
---@return boolean is_document
---@nodiscard
function Node:isDocument()
    return self.name == "#document"
end

--- [SHARED AND MENU]
---
--- Checks whether the node has no children.
---
---@return boolean is_empty
---@nodiscard
function Node:isEmpty()
    return self[ 1 ] == nil
end

--- [SHARED AND MENU]
---
--- Returns the value of the attribute with the given name or `nil` if not found.
---
---@param name string The name of the attribute to get.
---@return nil | string value The value of the attribute or `nil` if not found.
---@nodiscard
function Node:getAttribute( name )
    local attributes = self.attributes
    if attributes == nil then
        return nil
    end

    return attributes[ name ]
end

--- [SHARED AND MENU]
---
--- Sets the value of the attribute, new attributes are added last.
---
--- `true` sets a boolean attribute, `nil` or `false` removes it, arrays are joined with spaces.
---
---@param name string The name of the attribute to set.
---@param value any The value of the attribute.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:setAttribute( name, value )
    local attributes = self.attributes

    if value == nil or value == false then
        if attributes ~= nil and attributes[ name ] ~= nil then
            attributes[ name ] = nil

            local length = #attributes

            for i = 1, length, 1 do
                if attributes[ i ] == name then
                    for j = i, length - 1, 1 do
                        attributes[ j ] = attributes[ j + 1 ]
                    end

                    attributes[ length ] = nil
                    break
                end
            end

            if attributes[ 1 ] == nil then
                self.attributes = nil
            end
        end

        return self
    end

    value = attribute_value( value )
    if value == nil then
        return self:removeAttribute( name )
    end

    if attributes == nil then
        self.attributes = { name, [ name ] = value }
        return self
    end

    if attributes[ name ] == nil then
        attributes[ #attributes + 1 ] = name
    end

    attributes[ name ] = value
    return self
end

--- [SHARED AND MENU]
---
--- Checks whether the node has the attribute with the given name.
---
---@param name string The name of the attribute.
---@return boolean has_attribute
---@nodiscard
function Node:hasAttribute( name )
    local attributes = self.attributes
    return attributes ~= nil and attributes[ name ] ~= nil
end

--- [SHARED AND MENU]
---
--- Removes the attribute with the given name.
---
---@param name string The name of the attribute to remove.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:removeAttribute( name )
    return self:setAttribute( name, nil )
end

--- Checks whether the whitespace-separated class list contains the class name.
---
---@param class_str string
---@param name string
---@return boolean
local function has_class_name( class_str, name )
    if class_str == name then
        return true
    end

    local class_length = #class_str
    local start = 1

    ::class_loop::

    local name_start, name_end = string_find( class_str, name, start, true )
    if name_start == nil then
        return false
    end

    if (name_start == 1 or html_space[ string_byte( class_str, name_start - 1 ) ]) and
        (name_end == class_length or html_space[ string_byte( class_str, name_end + 1 ) ]) then
        return true
    end

    start = name_start + 1

    ---@diagnostic disable-next-line: missing-return
    goto class_loop
end

--- [SHARED AND MENU]
---
--- Checks whether the node has the given class in its `class` attribute.
---
---@param name string The class name.
---@return boolean has_class
---@nodiscard
function Node:hasClass( name )
    local attributes = self.attributes
    if attributes == nil then
        return false
    end

    local class_str = attributes.class
    return class_str ~= nil and has_class_name( class_str, name )
end

--- [SHARED AND MENU]
---
--- Adds the class to the `class` attribute of the node.
---
---@param name string The class name.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:addClass( name )
    local class_str = self:getAttribute( "class" )
    if class_str == nil or string_find( class_str, "[^ \t\n\f\r]" ) == nil then
        return self:setAttribute( "class", name )
    end

    if has_class_name( class_str, name ) then
        return self
    end

    return self:setAttribute( "class", class_str .. " " .. name )
end

--- [SHARED AND MENU]
---
--- Removes the class from the `class` attribute of the node, the attribute is removed when no classes are left.
---
---@param name string The class name.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:removeClass( name )
    local class_str = self:getAttribute( "class" )
    if class_str == nil or not has_class_name( class_str, name ) then
        return self
    end

    local names, name_count = {}, 0

    for class_name in string_gmatch( class_str, "[^ \t\n\f\r]+" ) do
        if class_name ~= name then
            name_count = name_count + 1
            names[ name_count ] = class_name
        end
    end

    if name_count == 0 then
        return self:setAttribute( "class", nil )
    end

    return self:setAttribute( "class", table_concat( names, " ", 1, name_count ) )
end

--- [SHARED AND MENU]
---
--- Appends children, see `html.h` for the accepted values; nodes are moved from their old parent.
---
---@param ... any The children to append.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:append( ... )
    local values = { ... }

    for i = 1, raw_select( "#", ... ), 1 do
        append_value( self, values[ i ] )
    end

    return self
end

--- [SHARED AND MENU]
---
--- Inserts a child at the given index, nodes are moved from their old parent first.
---
---@param index integer The index to insert at, clamped to the children range, negative indices count from the end (`-1` appends).
---@param value dreamwork.std.html.Child | any The child, values other than nodes and `html.raw` markup are converted to text.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:insert( index, value )
    local metatable = debug_getmetatable( value )

    if metatable == Node then
        ---@cast value dreamwork.std.html.Node
        check_insert( self, value )
        detach( value )
        value.parent = self
    elseif metatable ~= Raw and raw_type( value ) ~= "string" then
        value = tostring( value )
    end

    local length = #self

    if index < 0 then
        index = length + index + 2
    end

    if index < 1 then
        index = 1
    elseif index > length + 1 then
        index = length + 1
    end

    for i = length, index, -1 do
        self[ i + 1 ] = self[ i ]
    end

    self[ index ] = value
    return self
end

--- [SHARED AND MENU]
---
--- Removes the node from its parent.
---
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:detach()
    detach( self )
    return self
end

--- [SHARED AND MENU]
---
--- Removes the child at the given index or the given child node.
---
---@param child integer | dreamwork.std.html.Node The index of the child, negative indices count from the end, or the child node.
---@return dreamwork.std.html.Child | nil removed The removed child, or `nil` if not found.
function Node:remove( child )
    if is_node( child ) then
        ---@cast child dreamwork.std.html.Node
        if child.parent ~= self then
            return nil
        end

        detach( child )
        return child
    end

    ---@cast child integer

    local length = #self

    if child < 0 then
        child = length + child + 1
    end

    local value = self[ child ]
    if value == nil then
        return nil
    end

    if is_node( value ) then
        ---@cast value dreamwork.std.html.Node
        detach( value )
        return value
    end

    for i = child, length - 1, 1 do
        self[ i ] = self[ i + 1 ]
    end

    self[ length ] = nil
    return value
end

--- [SHARED AND MENU]
---
--- Removes all children of the node.
---
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:clear()
    for i = #self, 1, -1 do
        local child = self[ i ]
        if is_node( child ) then
            ---@cast child dreamwork.std.html.Node
            child.parent = nil
        end

        self[ i ] = nil
    end

    return self
end

---@param node dreamwork.std.html.Node
---@param buffer string[]
---@param count integer
---@return integer count
local function collect_text( node, buffer, count )
    for i = 1, #node, 1 do
        local child = node[ i ]
        if raw_type( child ) == "string" then
            ---@cast child string
            count = count + 1
            buffer[ count ] = child
        elseif is_node( child ) then
            ---@cast child dreamwork.std.html.Node
            count = collect_text( child, buffer, count )
        end
    end

    return count
end

--- [SHARED AND MENU]
---
--- Returns the text of the node and all its descendants, like `textContent` in the browser DOM, `html.raw` markup is skipped.
---
---@return string text
---@nodiscard
function Node:getText()
    local first = self[ 1 ]
    if first == nil then
        return ""
    end

    if self[ 2 ] == nil and raw_type( first ) == "string" then
        ---@cast first string
        return first
    end

    local buffer = {}
    return table_concat( buffer, "", 1, collect_text( self, buffer, 0 ) )
end

--- [SHARED AND MENU]
---
--- Replaces all children of the node with the given text.
---
---@param text string | any The text, other values are converted to strings.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:setText( text )
    self:clear()

    if raw_type( text ) ~= "string" then
        text = tostring( text )
    end

    if text ~= "" then
        self[ 1 ] = text
    end

    return self
end

--- [SHARED AND MENU]
---
--- Returns the first child element of the node, skipping text.
---
---@return dreamwork.std.html.Node | nil element
---@nodiscard
function Node:getFirstElement()
    for i = 1, #self, 1 do
        local child = self[ i ]
        if is_node( child ) then
            ---@cast child dreamwork.std.html.Node
            return child
        end
    end

    return nil
end

--- [SHARED AND MENU]
---
--- Returns the child elements of the node, skipping text.
---
---@return dreamwork.std.html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElements()
    local elements, count = {}, 0

    for i = 1, #self, 1 do
        local child = self[ i ]
        if is_node( child ) then
            count = count + 1
            elements[ count ] = child
        end
    end

    return elements, count
end

local selector_get, selector_match
do

    ---@alias dreamwork.std.html.Selector dreamwork.std.html.SelectorCompound[][]

    ---@class dreamwork.std.html.SelectorAttribute
    ---@field name string The name as written.
    ---@field lower string The lowercase name, HTML attribute names are case-insensitive.
    ---@field operator string | nil
    ---@field value string
    ---@field insensitive boolean

    ---@class dreamwork.std.html.SelectorPseudo
    ---@field name string
    ---@field a integer
    ---@field b integer
    ---@field group dreamwork.std.html.Selector | nil

    ---@class dreamwork.std.html.SelectorCompound
    ---@field combinator nil | string The relation to the compound on the left: `" "`, `">"`, `"+"` or `"~"`.
    ---@field tag nil | string
    ---@field id nil | string
    ---@field classes nil | string[]
    ---@field attributes nil | dreamwork.std.html.SelectorAttribute[]
    ---@field pseudos nil | dreamwork.std.html.SelectorPseudo[]

    --- Returns the position of the node among the element children of its parent and their count.
    ---
    ---@param node dreamwork.std.html.Node
    ---@param same_type boolean Whether only elements with the same name are counted.
    ---@return integer position
    ---@return integer count
    local function element_position( node, same_type )
        local parent = node.parent
        if parent == nil then
            return 1, 1
        end

        local name = node.name
        local position, count = 0, 0

        for i = 1, #parent, 1 do
            local child = parent[ i ]
            if is_node( child ) and (not same_type or child.name == name) then
                count = count + 1

                if child == node then
                    position = count
                end
            end
        end

        return position, count
    end

    --- Returns the element sibling of the node right before it.
    ---
    ---@param node dreamwork.std.html.Node
    ---@return dreamwork.std.html.Node | nil
    local function previous_element( node )
        local parent = node.parent
        if parent == nil then
            return nil
        end

        local previous

        for i = 1, #parent, 1 do
            local child = parent[ i ]
            if child == node then
                return previous
            elseif is_node( child ) then
                previous = child
            end
        end

        return nil
    end

    --- Parses the `an+b` argument of `:nth-child()`.
    ---
    ---@param argument string
    ---@param position integer The position of the argument in the selector, for errors.
    ---@return integer a
    ---@return integer b
    local function parse_nth( argument, position )
        argument = string_lower( string_gsub( argument, "%s+", "" ) )

        if argument == "odd" then
            return 2, 1
        elseif argument == "even" then
            return 2, 0
        end

        if string_find( argument, "^[+-]?%d+$" ) ~= nil then
            return 0, raw_tonumber( argument, 10 ) or 0
        end

        local a_str, b_str = string_match( argument, "^([+-]?%d*)n([+-]?%d*)$" )
        if a_str == nil then
            error( DecodeError( "invalid nth argument '" .. argument .. "'", position ), 5 )
        end

        local a
        if a_str == "" or a_str == "+" then
            a = 1
        elseif a_str == "-" then
            a = -1
        else
            a = raw_tonumber( a_str, 10 ) or 0
        end

        if b_str == "" then
            return a, 0
        end

        if string_byte( b_str, 1 ) == 0x2B --[[ + ]] then
            b_str = string_sub( b_str, 2 )
        end

        return a, raw_tonumber( b_str, 10 ) or 0
    end

    ---@param position integer
    ---@param a integer
    ---@param b integer
    ---@return boolean
    local function nth_match( position, a, b )
        if a == 0 then
            return position == b
        end

        local difference = position - b
        return difference % a == 0 and difference / a >= 0
    end

    ---@type table<string, boolean>
    local nth_pseudos = {
        [ "nth-child" ] = true,
        [ "nth-last-child" ] = true,
        [ "nth-of-type" ] = true,
        [ "nth-last-of-type" ] = true
    }

    local plain_pseudos = name_set( "first-child last-child only-child first-of-type last-of-type only-of-type empty root" )

    --- Compiles a CSS selector list.
    ---
    ---@param selector string
    ---@param offset integer The position of the selector in the outer selector, for errors in `:not()`.
    ---@return dreamwork.std.html.Selector
    local function selector_compile( selector, offset )
        local selector_length = #selector

        ---@type dreamwork.std.html.SelectorCompound[]
        local complex = {}

        ---@type dreamwork.std.html.Selector
        local group = { complex }

        ---@type dreamwork.std.html.SelectorCompound | nil
        local compound

        ---@type string | nil
        local combinator

        local position = 1

        ::selector_loop::

        local _, space_end = string_find( selector, "^%s*", position )
        local had_space = space_end >= position
        position = space_end + 1

        if position > selector_length then
            if compound == nil then
                error( DecodeError( "invalid selector, unexpected end", offset + position ), 4 )
            end

            return group
        end

        local uint8 = string_byte( selector, position )

        if uint8 == 0x2C --[[ , ]] then
            if compound == nil then
                error( DecodeError( "invalid selector, unexpected ','", offset + position ), 4 )
            end

            complex = {}
            group[ #group + 1 ] = complex
            compound, combinator = nil, nil

            position = position + 1
            goto selector_loop
        end

        if uint8 == 0x3E --[[ > ]] or uint8 == 0x2B --[[ + ]] or uint8 == 0x7E --[[ ~ ]] then
            if compound == nil then
                error( DecodeError( "invalid selector, unexpected combinator", offset + position ), 4 )
            end

            combinator = string_sub( selector, position, position )
            compound = nil

            position = position + 1
            goto selector_loop
        end

        if compound ~= nil and had_space then
            combinator = " "
            compound = nil
        end

        if compound == nil then
            compound = { combinator = combinator }
            complex[ #complex + 1 ] = compound
            combinator = nil
        end

        ---@cast compound dreamwork.std.html.SelectorCompound

        if uint8 == 0x2A --[[ * ]] then
            position = position + 1
        elseif uint8 == 0x23 --[[ # ]] or uint8 == 0x2E --[[ . ]] then
            local _, name_end, name = string_find( selector, "^([%w_%-\128-\255]+)", position + 1 )
            if name_end == nil then
                error( DecodeError( "invalid selector, expected a name", offset + position + 1 ), 4 )
            end

            if uint8 == 0x23 --[[ # ]] then
                compound.id = name
            else
                local classes = compound.classes
                if classes == nil then
                    compound.classes = { name }
                else
                    classes[ #classes + 1 ] = name
                end
            end

            position = name_end + 1
        elseif uint8 == 0x5B --[[ [ ]] then
            local _, name_end, name = string_find( selector, "^%[%s*([%w_:%-\128-\255]+)%s*", position )
            if name_end == nil then
                error( DecodeError( "invalid selector, expected an attribute name", offset + position + 1 ), 4 )
            end

            ---@type dreamwork.std.html.SelectorAttribute
            local attribute = { name = name, lower = string_lower( name ), value = "", insensitive = false }
            position = name_end + 1

            local _, operator_end, operator = string_find( selector, "^([~|%^%$%*]?=)%s*", position )
            if operator_end ~= nil then
                attribute.operator = operator
                position = operator_end + 1

                local _, value_end, _, value = string_find( selector, "^([\"'])(.-)%1", position )
                if value_end == nil then
                    _, value_end, value = string_find( selector, "^([^%s%]]+)", position )
                end

                if value_end == nil then
                    error( DecodeError( "invalid selector, expected an attribute value", offset + position ), 4 )
                end

                attribute.value = value
                position = value_end + 1

                local _, flag_end, flag = string_find( selector, "^%s+([iIsS])", position )
                if flag_end ~= nil then
                    if flag == "i" or flag == "I" then
                        attribute.insensitive = true
                        attribute.value = string_lower( value )
                    end

                    position = flag_end + 1
                end
            end

            local _, close_end = string_find( selector, "^%s*%]", position )
            if close_end == nil then
                error( DecodeError( "invalid selector, expected ']'", offset + position ), 4 )
            end

            position = close_end + 1

            local attributes = compound.attributes
            if attributes == nil then
                compound.attributes = { attribute }
            else
                attributes[ #attributes + 1 ] = attribute
            end
        elseif uint8 == 0x3A --[[ : ]] then
            local _, name_end, name = string_find( selector, "^:([%w%-]+)", position )
            if name_end == nil then
                error( DecodeError( "invalid selector, expected a pseudo-class", offset + position ), 4 )
            end

            local pseudo_position = position
            name = string_lower( name )
            position = name_end + 1

            ---@type dreamwork.std.html.SelectorPseudo
            local pseudo = { name = name, a = 0, b = 0 }

            if name == "not" or nth_pseudos[ name ] then
                local _, argument_end = string_find( selector, "^%b()", position )
                if argument_end == nil then
                    error( DecodeError( "invalid selector, expected '(' after ':" .. name .. "'", offset + position ), 4 )
                end

                local argument = string_sub( selector, position + 1, argument_end - 1 )

                if name == "not" then
                    pseudo.group = selector_compile( argument, offset + position )
                else
                    pseudo.a, pseudo.b = parse_nth( argument, offset + position + 1 )
                end

                position = argument_end + 1
            elseif not plain_pseudos[ name ] then
                error( DecodeError( "invalid selector, unsupported pseudo-class ':" .. name .. "'", offset + pseudo_position ), 4 )
            end

            local pseudos = compound.pseudos
            if pseudos == nil then
                compound.pseudos = { pseudo }
            else
                pseudos[ #pseudos + 1 ] = pseudo
            end
        else
            local _, name_end, name = string_find( selector, "^([%w_%-\128-\255]+)", position )
            if name_end == nil then
                error( DecodeError( "invalid selector, unexpected '" .. string_sub( selector, position, position ) .. "'", offset + position ), 4 )
            end

            compound.tag = string_lower( name )
            position = name_end + 1
        end

        ---@diagnostic disable-next-line: missing-return
        goto selector_loop
    end

    ---@type table<string, dreamwork.std.html.Selector>
    local cache = {}
    local cache_size = 0

    --- Returns the compiled selector list, compiled selectors are reused.
    ---
    ---@param selector string
    ---@return dreamwork.std.html.Selector
    function selector_get( selector )
        local group = cache[ selector ]
        if group ~= nil then
            return group
        end

        group = selector_compile( selector, 0 )

        if cache_size == SELECTOR_CACHE_SIZE then
            cache, cache_size = {}, 0
        end

        cache[ selector ] = group
        cache_size = cache_size + 1

        return group
    end

    ---@param value string
    ---@param attribute dreamwork.std.html.SelectorAttribute
    ---@return boolean
    local function attribute_match( value, attribute )
        local operator = attribute.operator
        if operator == nil then
            return true
        end

        if attribute.insensitive then
            value = string_lower( value )
        end

        local expected = attribute.value

        if operator == "=" then
            return value == expected
        elseif operator == "~=" then
            return expected ~= "" and string_find( expected, "%s" ) == nil and has_class_name( value, expected )
        elseif operator == "|=" then
            return value == expected or string_sub( value, 1, #expected + 1 ) == expected .. "-"
        elseif expected == "" then
            return false
        elseif operator == "^=" then
            return string_sub( value, 1, #expected ) == expected
        elseif operator == "$=" then
            return string_sub( value, - #expected ) == expected
        else -- *=
            return string_find( value, expected, 1, true ) ~= nil
        end
    end

    ---@param node dreamwork.std.html.Node
    ---@param compound dreamwork.std.html.SelectorCompound
    ---@return boolean
    local function compound_match( node, compound )
        local tag = compound.tag
        if tag ~= nil and node.name ~= tag and string_lower( node.name ) ~= tag then
            return false
        end

        local attributes = node.attributes

        local id = compound.id
        if id ~= nil and (attributes == nil or attributes.id ~= id) then
            return false
        end

        local classes = compound.classes
        if classes ~= nil then
            local class_str = attributes and attributes.class
            if class_str == nil then
                return false
            end

            for i = 1, #classes, 1 do
                if not has_class_name( class_str, classes[ i ] ) then
                    return false
                end
            end
        end

        local attribute_selectors = compound.attributes
        if attribute_selectors ~= nil then
            if attributes == nil then
                return false
            end

            for i = 1, #attribute_selectors, 1 do
                local attribute = attribute_selectors[ i ]

                local value = attributes[ attribute.name ] or attributes[ attribute.lower ]
                if value == nil or not attribute_match( value, attribute ) then
                    return false
                end
            end
        end

        local pseudos = compound.pseudos
        if pseudos ~= nil then
            for i = 1, #pseudos, 1 do
                local pseudo = pseudos[ i ]
                local name = pseudo.name

                local matched
                if name == "not" then
                    matched = not selector_match( node, pseudo.group )
                elseif name == "empty" then
                    matched = node[ 1 ] == nil
                elseif name == "root" then
                    local parent = node.parent
                    matched = parent == nil or parent.name == "#document"
                else
                    local same_type = string_find( name, "of-type", 1, true ) ~= nil

                    local element_index, element_count = element_position( node, same_type )

                    if name == "first-child" or name == "first-of-type" then
                        matched = element_index == 1
                    elseif name == "last-child" or name == "last-of-type" then
                        matched = element_index == element_count
                    elseif name == "only-child" or name == "only-of-type" then
                        matched = element_count == 1
                    elseif name == "nth-child" or name == "nth-of-type" then
                        matched = nth_match( element_index, pseudo.a, pseudo.b )
                    else -- nth-last-child, nth-last-of-type
                        matched = nth_match( element_count - element_index + 1, pseudo.a, pseudo.b )
                    end
                end

                if not matched then
                    return false
                end
            end
        end

        return true
    end

    ---@param node dreamwork.std.html.Node
    ---@return boolean
    local function is_element( node )
        return node.name ~= "#document"
    end

    ---@param node dreamwork.std.html.Node
    ---@param complex dreamwork.std.html.SelectorCompound[]
    ---@param index integer
    ---@return boolean
    local function complex_match( node, complex, index )
        local compound = complex[ index ]
        if not compound_match( node, compound ) then
            return false
        end

        if index == 1 then
            return true
        end

        local combinator = compound.combinator

        if combinator == ">" then
            local parent = node.parent
            return parent ~= nil and is_element( parent ) and complex_match( parent, complex, index - 1 )
        elseif combinator == "+" then
            local previous = previous_element( node )
            return previous ~= nil and complex_match( previous, complex, index - 1 )
        elseif combinator == "~" then
            local parent = node.parent
            if parent == nil then
                return false
            end

            for i = 1, #parent, 1 do
                local child = parent[ i ]
                if child == node then
                    return false
                end

                if is_node( child ) then
                    ---@cast child dreamwork.std.html.Node
                    if complex_match( child, complex, index - 1 ) then
                        return true
                    end
                end
            end

            return false
        else -- descendant
            local parent = node.parent

            while parent ~= nil and is_element( parent ) do
                if complex_match( parent, complex, index - 1 ) then
                    return true
                end

                parent = parent.parent
            end

            return false
        end
    end

    --- Checks whether the node matches any selector of the compiled selector list.
    ---
    ---@param node dreamwork.std.html.Node
    ---@param group dreamwork.std.html.Selector
    ---@return boolean
    function selector_match( node, group )
        if not is_element( node ) then
            return false
        end

        for i = 1, #group, 1 do
            local complex = group[ i ]
            if complex_match( node, complex, #complex ) then
                return true
            end
        end

        return false
    end

end

--- Collects the descendant elements of the node that pass the predicate in document order.
---
---@param node dreamwork.std.html.Node
---@param predicate fun( node: dreamwork.std.html.Node, argument: any ): boolean
---@param argument any
---@param results dreamwork.std.html.Node[]
---@param count integer
---@param first_only boolean
---@return integer count
local function search( node, predicate, argument, results, count, first_only )
    for i = 1, #node, 1 do
        local child = node[ i ]
        if is_node( child ) then
            ---@cast child dreamwork.std.html.Node

            if predicate( child, argument ) then
                count = count + 1
                results[ count ] = child

                if first_only then
                    return count
                end
            end

            count = search( child, predicate, argument, results, count, first_only )

            if first_only and count ~= 0 then
                return count
            end
        end
    end

    return count
end

---@param node dreamwork.std.html.Node
---@param id string
---@return boolean
local function predicate_id( node, id )
    local attributes = node.attributes
    return attributes ~= nil and attributes.id == id
end

---@param node dreamwork.std.html.Node
---@param name string
---@return boolean
local function predicate_tag( node, name )
    return name == "*" or node.name == name or string_lower( node.name ) == name
end

---@param node dreamwork.std.html.Node
---@param names string[]
---@return boolean
local function predicate_classes( node, names )
    local attributes = node.attributes
    if attributes == nil then
        return false
    end

    local class_str = attributes.class
    if class_str == nil then
        return false
    end

    for i = 1, #names, 1 do
        if not has_class_name( class_str, names[ i ] ) then
            return false
        end
    end

    return true
end

--- [SHARED AND MENU]
---
--- Returns the first descendant element with the given `id`, or `nil` if not found.
---
---@param id string The id of the element.
---@return dreamwork.std.html.Node | nil element
---@nodiscard
function Node:getElementById( id )
    local results = {}
    search( self, predicate_id, id, results, 0, true )
    return results[ 1 ]
end

--- [SHARED AND MENU]
---
--- Returns all descendant elements with the given tag name, `*` matches all elements.
---
---@param name string The tag name, case-insensitive.
---@return dreamwork.std.html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElementsByTagName( name )
    local results = {}
    return results, search( self, predicate_tag, string_lower( name ), results, 0, false )
end

--- [SHARED AND MENU]
---
--- Returns all descendant elements that have all of the given whitespace-separated classes.
---
---@param names string The class names, separated by whitespace.
---@return dreamwork.std.html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElementsByClassName( names )
    local list, list_length = {}, 0

    for name in string_gmatch( names, "[^ \t\n\f\r]+" ) do
        list_length = list_length + 1
        list[ list_length ] = name
    end

    local results = {}

    if list_length == 0 then
        return results, 0
    end

    return results, search( self, predicate_classes, list, results, 0, false )
end

--- [SHARED AND MENU]
---
--- Returns the first descendant element matching the CSS selector, or `nil` if not found.
---
--- Supported: type, `*`, `#id`, `.class`, attributes `[a]`, `[a=v]`, `[a~=v]`, `[a|=v]`, `[a^=v]`, `[a$=v]`, `[a*=v]` with optional `i` flag,
--- combinators ` `, `>`, `+`, `~`, selector lists `,`,
--- pseudo-classes `:first-child`, `:last-child`, `:only-child`, `:nth-child()`, `:nth-last-child()`, the `-of-type` variants, `:empty`, `:root` and `:not()`.
---
--- Invalid selectors raise a `DecodeError` with the position in the selector.
---
---@param selector string The CSS selector.
---@return dreamwork.std.html.Node | nil element
---@nodiscard
function Node:querySelector( selector )
    local results = {}
    search( self, selector_match, selector_get( selector ), results, 0, true )
    return results[ 1 ]
end

--- [SHARED AND MENU]
---
--- Returns all descendant elements matching the CSS selector in document order, see `:querySelector()` for the supported syntax.
---
---@param selector string The CSS selector.
---@return dreamwork.std.html.Node[] elements
---@return integer count
---@nodiscard
function Node:querySelectorAll( selector )
    local results = {}
    return results, search( self, selector_match, selector_get( selector ), results, 0, false )
end

--- [SHARED AND MENU]
---
--- Checks whether the node matches the CSS selector, see `:querySelector()` for the supported syntax.
---
---@param selector string The CSS selector.
---@return boolean is_matching
---@nodiscard
function Node:matches( selector )
    return selector_match( self, selector_get( selector ) )
end

--- [SHARED AND MENU]
---
--- Returns the closest element matching the CSS selector, starting with the node itself and going up through its ancestors.
---
---@param selector string The CSS selector.
---@return dreamwork.std.html.Node | nil element
---@nodiscard
function Node:closest( selector )
    local group = selector_get( selector )

    ---@type dreamwork.std.html.Node | nil
    local node = self

    while node ~= nil do
        if selector_match( node, group ) then
            return node
        end

        node = node.parent
    end

    return nil
end

local encode_children
do

    -- names that can not break out of the tag when written
    local element_name_pattern = "^%a[^%s%c/>]*$"
    local attribute_name_pattern = "^[^%s%c/>=]+$"

    -- names that passed the check, `true` for element names, `false` for attribute names
    ---@type table<string, boolean>
    local valid_names = {}
    local valid_count = 0

    ---@param name string
    ---@param is_element boolean
    local function remember_name( name, is_element )
        if valid_count == 1024 then
            valid_names, valid_count = {}, 0
        end

        valid_names[ name ] = is_element
        valid_count = valid_count + 1
    end

    ---@type table<integer, string>
    local indent_cache = setmetatable( {}, {
        __index = function( self, depth )
            local indent = "\n" .. string_byteRep( 0x20, depth * 2 )
            self[ depth ] = indent
            return indent
        end
    } )

    ---@param buffer string[]
    ---@param size integer
    ---@param name string
    ---@param value any
    ---@return integer size
    local function encode_attribute( buffer, size, name, value )
        if valid_names[ name ] ~= false then
            if raw_type( name ) ~= "string" or string_find( name, attribute_name_pattern ) == nil then
                error( EncodeError( "invalid attribute name '" .. tostring( name ) .. "'", name ), 5 )
            end

            remember_name( name, false )
        end

        if raw_type( value ) ~= "string" then
            value = attribute_value( value )
            if value == nil then
                return size
            end
        end

        size = size + 1

        if value == "" then
            buffer[ size ] = " " .. name
        else
            buffer[ size ] = " " .. name .. "=\"" .. escape_attribute( value ) .. "\""
        end

        return size
    end

    ---@param a any
    ---@param b any
    ---@return boolean
    local function name_less( a, b )
        return tostring( a ) < tostring( b )
    end

    --- Writes the attributes, listed names first, then the unlisted names sorted.
    ---
    ---@param buffer string[]
    ---@param size integer
    ---@param attributes dreamwork.std.html.Attributes
    ---@return integer size
    local function encode_attributes( buffer, size, attributes )
        local listed = #attributes

        for i = 1, listed, 1 do
            local name = attributes[ i ]

            local value = attributes[ name ]
            if value ~= nil then
                size = encode_attribute( buffer, size, name, value )
            end
        end

        local named = 0

        for key in raw_pairs( attributes ) do
            if raw_type( key ) ~= "number" then
                named = named + 1
            end
        end

        if named == listed then
            return size
        end

        local seen = {}

        for i = 1, listed, 1 do
            seen[ attributes[ i ] ] = true
        end

        local unlisted, unlisted_count = {}, 0

        for key in raw_pairs( attributes ) do
            if raw_type( key ) ~= "number" and not seen[ key ] then
                unlisted_count = unlisted_count + 1
                unlisted[ unlisted_count ] = key
            end
        end

        table_sort( unlisted, name_less )

        for i = 1, unlisted_count, 1 do
            local name = unlisted[ i ]
            size = encode_attribute( buffer, size, name, attributes[ name ] )
        end

        return size
    end

    --- Raises an error when raw text would end its element early.
    ---
    ---@param name string
    ---@param text string
    local function check_raw_text( name, text )
        if string_find( text, "</", 1, true ) == nil then
            return
        end

        local lower = string_lower( text )
        local pattern = "</" .. name
        local start = 1

        ::raw_loop::

        local _, pattern_end = string_find( lower, pattern, start, true )
        if pattern_end == nil then
            return
        end

        local uint8 = string_byte( lower, pattern_end + 1 )
        if uint8 == nil or uint8 == 0x2F --[[ / ]] or uint8 == 0x3E --[[ > ]] or html_space[ uint8 ] then
            error( EncodeError( "'</" .. name .. "' can not be written inside <" .. name .. ">", text ), 5 )
        end

        start = pattern_end + 1
        goto raw_loop
    end

    --- Checks whether the pretty printer writes the children of the node on separate lines.
    ---
    ---@param node dreamwork.std.html.Node
    ---@param foreign boolean
    ---@return boolean
    local function is_block( node, foreign )
        if not foreign then
            local name = node.name
            if preformatted[ name ] or raw_elements[ name ] ~= nil then
                return false
            end
        end

        local has_element = false

        for i = 1, #node, 1 do
            local child = node[ i ]
            if raw_type( child ) == "string" then
                ---@cast child string
                if string_find( child, "[^ \t\n\f\r]" ) ~= nil then
                    return false
                end
            elseif is_node( child ) then
                if not foreign and inline_elements[ child.name ] then
                    return false
                end

                has_element = true
            else
                return false
            end
        end

        return has_element
    end

    local encode_node

    --- Writes the children of the node, each block child on its own line when `pretty` is set.
    ---
    ---@param buffer string[]
    ---@param size integer
    ---@param node dreamwork.std.html.Node
    ---@param foreign boolean Whether the children are `svg` or `math` content.
    ---@param depth integer
    ---@param max_depth integer
    ---@param pretty boolean
    ---@return integer size
    function encode_children( buffer, size, node, foreign, depth, max_depth, pretty )
        local is_document = node.name == "#document"
        local block = pretty and (is_document or is_block( node, foreign ))

        local child_depth = is_document and depth or depth + 1

        for i = 1, #node, 1 do
            local child = node[ i ]

            if raw_type( child ) == "string" then
                ---@cast child string
                if not block then
                    size = size + 1
                    buffer[ size ] = escape_text( child )
                elseif string_find( child, "[^ \t\n\f\r]" ) ~= nil then
                    -- text in a document
                    if size ~= 0 then
                        size = size + 1
                        buffer[ size ] = indent_cache[ child_depth ]
                    end

                    size = size + 1
                    buffer[ size ] = escape_text( child )
                end
            else
                local metatable = debug_getmetatable( child )

                if metatable == Node then
                    if block and size ~= 0 then
                        size = size + 1
                        buffer[ size ] = indent_cache[ child_depth ]
                    end

                    size = encode_node( buffer, size, child, foreign, child_depth, max_depth, block )
                elseif metatable == Raw then
                    size = size + 1
                    buffer[ size ] = child.markup
                else
                    error( EncodeError( "invalid child of type '" .. raw_type( child ) .. "'", child ), 4 )
                end
            end
        end

        if block and not is_document and #node ~= 0 then
            size = size + 1
            buffer[ size ] = indent_cache[ depth ]
        end

        return size
    end

    ---@param buffer string[]
    ---@param size integer
    ---@param node dreamwork.std.html.Node
    ---@param foreign boolean Whether the parent is `svg` or `math` content.
    ---@param depth integer
    ---@param max_depth integer
    ---@param pretty boolean
    ---@return integer size
    function encode_node( buffer, size, node, foreign, depth, max_depth, pretty )
        if depth > max_depth then
            error( EncodeError( "maximum nesting depth exceeded (circular reference?)", node ), 3 )
        end

        local name = node.name

        if name == "#document" then
            local doctype = node.doctype
            if doctype ~= nil then
                if string_find( doctype, ">", 1, true ) ~= nil then
                    error( EncodeError( "invalid DOCTYPE '" .. doctype .. "'", node ), 3 )
                end

                size = size + 1
                buffer[ size ] = "<!DOCTYPE " .. doctype .. ">"
            end

            return encode_children( buffer, size, node, false, depth, max_depth, pretty )
        end

        if valid_names[ name ] ~= true then
            if raw_type( name ) ~= "string" or string_find( name, element_name_pattern ) == nil then
                error( EncodeError( "invalid element name '" .. tostring( name ) .. "'", node ), 3 )
            end

            remember_name( name, true )
        end

        if not foreign and (name == "svg" or name == "math") then
            foreign = true
        end

        size = size + 1
        buffer[ size ] = "<" .. name

        local attributes = node.attributes
        if attributes ~= nil then
            size = encode_attributes( buffer, size, attributes )
        end

        local length = #node

        if foreign then
            if length == 0 then
                size = size + 1
                buffer[ size ] = "/>"
                return size
            end
        elseif void_elements[ name ] then
            if length ~= 0 then
                error( EncodeError( "void element <" .. name .. "> can not have children", node ), 3 )
            end

            size = size + 1
            buffer[ size ] = ">"
            return size
        end

        size = size + 1
        buffer[ size ] = ">"

        local raw_kind = nil
        if not foreign then
            raw_kind = raw_elements[ name ]
        end

        if raw_kind ~= nil then
            -- a line break right after the start tag is dropped by the parser
            local first = node[ 1 ]
            if name == "textarea" and raw_type( first ) == "string" and string_byte( first --[[@as string]], 1 ) == 0x0A --[[ \n ]] then
                size = size + 1
                buffer[ size ] = "\n"
            end

            for i = 1, length, 1 do
                local child = node[ i ]

                if raw_type( child ) == "string" then
                    ---@cast child string
                    if raw_kind then
                        child = escape_text( child )
                    else
                        check_raw_text( name, child )
                    end

                    size = size + 1
                    buffer[ size ] = child
                elseif debug_getmetatable( child ) == Raw then
                    size = size + 1
                    buffer[ size ] = child.markup
                else
                    error( EncodeError( "<" .. name .. "> can only contain text", node ), 3 )
                end
            end
        else
            -- a line break right after these start tags is dropped by the parser
            if not foreign and (name == "pre" or name == "listing") then
                local first = node[ 1 ]
                if raw_type( first ) == "string" and string_byte( first --[[@as string]], 1 ) == 0x0A --[[ \n ]] then
                    size = size + 1
                    buffer[ size ] = "\n"
                end
            end

            size = encode_children( buffer, size, node, foreign and name ~= "foreignObject", depth, max_depth, pretty )
        end

        size = size + 1
        buffer[ size ] = "</" .. name .. ">"

        return size
    end

    --- [SHARED AND MENU]
    ---
    --- Writes the node as HTML, like `outerHTML` in the browser DOM, documents start with their DOCTYPE.
    ---
    --- Text and attribute values are escaped, empty `svg` and `math` elements are self-closed.
    ---
    --- Raises an `EncodeError` instead of writing output that a browser would parse differently:
    --- invalid tag or attribute names, `</script` inside `script` (also `style` and the other raw text elements),
    --- elements inside raw text elements, children of void elements and nesting deeper than `max_depth` (circular references).
    ---
    --- Pretty output puts the children of elements that contain only elements (not `span`, `a` and other inline ones) on separate lines,
    --- text is never changed.
    ---
    ---@param node dreamwork.std.html.Node The node to write.
    ---@param pretty boolean? Whether to indent elements, defaults to `false`.
    ---@param max_depth integer? The maximum nesting depth, defaults to `512`.
    ---@return string markup The HTML.
    ---@nodiscard
    function html.encode( node, pretty, max_depth )
        local buffer = {}
        local size = encode_node( buffer, 0, node, namespace_of( node.parent ) ~= nil, 0, max_depth or MAX_DEPTH, pretty == true )
        return table_concat( buffer, "", 1, size )
    end

end

--- [SHARED AND MENU]
---
--- Returns the HTML of this node, see `html.encode`.
---
---@param pretty boolean? Whether to indent elements, defaults to `false`.
---@return string markup The HTML.
---@nodiscard
function Node:toString( pretty )
    return html.encode( self, pretty )
end

--- [SHARED AND MENU]
---
--- Returns the HTML of the children of this node, like `innerHTML` in the browser DOM.
---
---@return string markup The HTML of the children.
---@nodiscard
function Node:getInnerHTML()
    local buffer = {}
    local name = self.name

    if name ~= "#document" and namespace_of( self ) == nil and raw_elements[ name ] ~= nil then
        -- written like the element itself, without the tags
        local markup = html.encode( self )
        return string_sub( markup, string_find( markup, ">", 1, true ) + 1, -(#name + 4) )
    end

    local size = encode_children( buffer, 0, self, namespace_of( self ) ~= nil and name ~= "foreignObject", 0, MAX_DEPTH, false )
    return table_concat( buffer, "", 1, size )
end

---@return string
---@protected
function Node:__tostring()
    return html.encode( self )
end

---@return string
---@protected
function Node:__represent()
    local attributes = self.attributes
    if attributes == nil or attributes[ 1 ] == nil then
        return string_format( "html.Node: %p <%s>", self, self.name )
    end

    return string_format( "html.Node: %p <%s %s>", self, self.name, table_concat( attributes, " " ) )
end

local parse
do

    -- the tree builder keeps its state in upvalues: parsing is never re-entered, and closures over locals of
    -- the parse loop would make its backward `goto` close upvalues, which LuaJIT can not compile (NYI: UCLO)

    local special = name_set( [[
        address applet area article aside base basefont bgsound blockquote body br button caption center col colgroup dd details
        dir div dl dt embed fieldset figcaption figure footer form frame frameset h1 h2 h3 h4 h5 h6 head header hgroup hr html
        iframe img input keygen li link listing main marquee menu meta nav noembed noframes noscript object ol p param plaintext
        pre script search section select source style summary table tbody td template textarea tfoot th thead title tr track ul wbr xmp
    ]] )

    -- `svg` elements whose children are HTML, `math` elements that end scopes
    local special_svg = name_set( "foreignObject desc title" )
    local special_math = name_set( "mi mo mn ms mtext annotation-xml" )

    local scope_html = name_set( "applet caption html table td th marquee object template" )
    local formatting = name_set( "a b big code em font i nobr s small strike strong tt u" )
    local closes_p = name_set( [[
        address article aside blockquote center details dialog dir div dl fieldset figcaption figure footer header hgroup main menu nav
        ol p search section summary ul h1 h2 h3 h4 h5 h6 pre listing form plaintext table hr xmp
    ]] )
    local headings = name_set( "h1 h2 h3 h4 h5 h6" )
    local implied_end = name_set( "dd dt li optgroup option p rb rp rt rtc" )
    local markers = name_set( "applet caption marquee object td th template" )
    local table_context = name_set( "table tbody thead tfoot tr" )
    local table_parts = name_set( "caption col colgroup tbody td tfoot th thead tr" )
    local context_table = name_set( "table template html" )
    -- the table itself stops the clearing too, rows and cells get their implied parents then
    local context_section = name_set( "tbody tfoot thead table template html" )
    local context_row = name_set( "tr tbody tfoot thead table template html" )

    -- start tags that end `svg` and `math` content
    local breakout = name_set( [[
        b big blockquote body br center code dd div dl dt em embed h1 h2 h3 h4 h5 h6 head hr i img li listing menu meta nobr ol p pre
        ruby s small span strong strike sub sup table tt u ul var
    ]] )

    -- the active formatting elements list marker
    local MARKER = {}

    -- the stack of open elements, the document (and the context element of fragments) at the bottom
    ---@type dreamwork.std.html.Node[]
    local stack = {}
    local stack_size = 0

    -- the size of the stack that is never popped
    local stack_base = 1

    ---@type table<dreamwork.std.html.Node, boolean>
    local open = {}

    ---@type dreamwork.std.html.Node[]
    local formatting_list = {}
    local formatting_size = 0

    ---@type table<dreamwork.std.html.Node, "svg" | "math">
    local foreign = {}

    local table_count = 0
    local preserve_count = 0
    local foster = false
    local collapse = false
    local max_depth = MAX_DEPTH

    ---@param name string
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@return dreamwork.std.html.Node
    local function create_element( name, attributes )
        return setmetatable( { name = name, attributes = attributes }, Node )
    end

    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@return dreamwork.std.html.Attributes | nil
    local function copy_attributes( attributes )
        if attributes == nil then
            return nil
        end

        local copy = {}

        for i = 1, #attributes, 1 do
            local name = attributes[ i ]
            copy[ i ] = name
            copy[ name ] = attributes[ name ]
        end

        return copy
    end

    ---@param a dreamwork.std.html.Attributes | nil
    ---@param b dreamwork.std.html.Attributes | nil
    ---@return boolean
    local function same_attributes( a, b )
        if a == nil or b == nil then
            return a == b
        end

        local length = #a
        if length ~= #b then
            return false
        end

        for i = 1, length, 1 do
            local name = a[ i ]
            if a[ name ] ~= b[ name ] then
                return false
            end
        end

        return true
    end

    local function clear_to_marker()
        while formatting_size ~= 0 do
            local entry = formatting_list[ formatting_size ]
            formatting_list[ formatting_size ] = nil
            formatting_size = formatting_size - 1

            if entry == MARKER then
                return
            end
        end
    end

    ---@param node dreamwork.std.html.Node
    local function push( node )
        stack_size = stack_size + 1
        stack[ stack_size ] = node
        open[ node ] = true

        if foreign[ node ] == nil then
            local name = node.name
            if name == "table" then
                table_count = table_count + 1
            elseif preformatted[ name ] then
                preserve_count = preserve_count + 1
            end
        end
    end

    --- Updates the bookkeeping for a node that left the stack.
    ---
    ---@param node dreamwork.std.html.Node
    local function untrack( node )
        open[ node ] = nil

        if foreign[ node ] == nil then
            local name = node.name
            if name == "table" then
                table_count = table_count - 1
            elseif preformatted[ name ] then
                preserve_count = preserve_count - 1
            elseif markers[ name ] then
                clear_to_marker()
            end
        end
    end

    ---@return dreamwork.std.html.Node
    local function pop()
        local node = stack[ stack_size ]
        stack[ stack_size ] = nil
        stack_size = stack_size - 1

        untrack( node )
        return node
    end

    ---@param node dreamwork.std.html.Node
    local function pop_until( node )
        while stack_size > stack_base do
            if pop() == node then
                return
            end
        end
    end

    ---@param name string
    local function pop_until_name( name )
        while stack_size > stack_base do
            local node = pop()
            if node.name == name and foreign[ node ] == nil then
                return
            end
        end
    end

    ---@param node dreamwork.std.html.Node
    ---@return integer | nil
    local function stack_position( node )
        for i = stack_size, 1, -1 do
            if stack[ i ] == node then
                return i
            end
        end

        return nil
    end

    ---@param position integer
    local function stack_remove( position )
        local node = stack[ position ]

        for i = position, stack_size - 1, 1 do
            stack[ i ] = stack[ i + 1 ]
        end

        stack[ stack_size ] = nil
        stack_size = stack_size - 1

        untrack( node )
    end

    ---@param position integer
    ---@param node dreamwork.std.html.Node
    local function stack_insert( position, node )
        for i = stack_size, position, -1 do
            stack[ i + 1 ] = stack[ i ]
        end

        stack[ position ] = node
        stack_size = stack_size + 1
        open[ node ] = true
    end

    ---@param node dreamwork.std.html.Node
    ---@return boolean
    local function is_special( node )
        local namespace = foreign[ node ]
        if namespace == nil then
            return special[ node.name ] == true
        elseif namespace == "svg" then
            return special_svg[ node.name ] == true
        end

        return special_math[ node.name ] == true
    end

    --- Checks whether the node ends the element scope of the given kind.
    ---
    ---@param node dreamwork.std.html.Node
    ---@param kind nil | "list" | "button" | "table"
    ---@return boolean
    local function is_boundary( node, kind )
        local name, namespace = node.name, foreign[ node ]

        if kind == "table" then
            return namespace == nil and context_table[ name ] == true
        elseif namespace == "svg" then
            return special_svg[ name ] == true
        elseif namespace == "math" then
            return special_math[ name ] == true
        elseif scope_html[ name ] then
            return true
        elseif kind == "list" then
            return name == "ol" or name == "ul"
        elseif kind == "button" then
            return name == "button"
        end

        return false
    end

    --- Returns the stack position of the HTML element with the name if it is in scope.
    ---
    ---@param name string
    ---@param kind nil | "list" | "button" | "table"
    ---@return integer | nil
    local function in_scope( name, kind )
        for i = stack_size, stack_base + 1, -1 do
            local node = stack[ i ]
            if node.name == name and foreign[ node ] == nil then
                return i
            end

            if is_boundary( node, kind ) then
                return nil
            end
        end

        return nil
    end

    ---@param target dreamwork.std.html.Node
    ---@return boolean
    local function node_in_scope( target )
        for i = stack_size, stack_base + 1, -1 do
            local node = stack[ i ]
            if node == target then
                return true
            end

            if is_boundary( node, nil ) then
                return false
            end
        end

        return false
    end

    ---@param except string | nil
    local function generate_implied( except )
        while stack_size > stack_base do
            local node = stack[ stack_size ]

            local name = node.name
            if foreign[ node ] ~= nil or not implied_end[ name ] or name == except then
                return
            end

            pop()
        end
    end

    local function close_p()
        if in_scope( "p", "button" ) ~= nil then
            generate_implied( "p" )
            pop_until_name( "p" )
        end
    end

    ---@param parent dreamwork.std.html.Node
    ---@param index integer | nil
    ---@param value dreamwork.std.html.Node | string
    local function insert_at( parent, index, value )
        if index == nil then
            parent[ #parent + 1 ] = value
            return
        end

        for i = #parent, index, -1 do
            parent[ i + 1 ] = parent[ i ]
        end

        parent[ index ] = value
    end

    --- Returns where foster-parented content goes: right before the last open table.
    ---
    ---@return dreamwork.std.html.Node parent
    ---@return integer | nil index
    local function foster_target()
        for i = stack_size, stack_base + 1, -1 do
            local node = stack[ i ]
            if node.name == "table" and foreign[ node ] == nil then
                local parent = node.parent
                if parent ~= nil then
                    for j = #parent, 1, -1 do
                        if parent[ j ] == node then
                            return parent, j
                        end
                    end
                end

                return stack[ i - 1 ], nil
            end
        end

        return stack[ stack_size ], nil
    end

    ---@param node dreamwork.std.html.Node
    local function insert_node( node )
        local parent, index = stack[ stack_size ], nil

        if foster and table_context[ parent.name ] and foreign[ parent ] == nil then
            parent, index = foster_target()
        end

        node.parent = parent
        insert_at( parent, index, node )
    end

    ---@param text string
    local function insert_text( text )
        local parent, index = stack[ stack_size ], nil

        if foster and table_context[ parent.name ] and foreign[ parent ] == nil then
            parent, index = foster_target()
        end

        if index == nil then
            local length = #parent

            local last = parent[ length ]
            if raw_type( last ) == "string" then
                parent[ length ] = last .. text
            else
                parent[ length + 1 ] = text
            end

            return
        end

        local previous = parent[ index - 1 ]
        if raw_type( previous ) == "string" then
            parent[ index - 1 ] = previous .. text
        else
            insert_at( parent, index, text )
        end
    end

    ---@param name string
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@param keep_open boolean
    ---@return dreamwork.std.html.Node
    local function insert_element( name, attributes, keep_open )
        local node = create_element( name, attributes )
        insert_node( node )

        -- like in browsers, too deep elements are inserted, but their content goes next to them
        if keep_open and stack_size <= max_depth then
            push( node )
        end

        return node
    end

    ---@param node dreamwork.std.html.Node
    ---@return integer | nil
    local function formatting_index( node )
        for i = formatting_size, 1, -1 do
            if formatting_list[ i ] == node then
                return i
            end
        end

        return nil
    end

    ---@param index integer
    local function formatting_remove( index )
        for i = index, formatting_size - 1, 1 do
            formatting_list[ i ] = formatting_list[ i + 1 ]
        end

        formatting_list[ formatting_size ] = nil
        formatting_size = formatting_size - 1
    end

    ---@param index integer
    ---@param node dreamwork.std.html.Node
    local function formatting_insert( index, node )
        for i = formatting_size, index, -1 do
            formatting_list[ i + 1 ] = formatting_list[ i ]
        end

        formatting_list[ index ] = node
        formatting_size = formatting_size + 1
    end

    --- Adds a formatting element, at most three equal elements are kept after the last marker.
    ---
    ---@param node dreamwork.std.html.Node
    local function formatting_push( node )
        local name, attributes = node.name, node.attributes
        local equal_count, earliest = 0, nil

        for i = formatting_size, 1, -1 do
            local entry = formatting_list[ i ]
            if entry == MARKER then
                break
            end

            if entry.name == name and same_attributes( entry.attributes, attributes ) then
                equal_count = equal_count + 1
                earliest = i
            end
        end

        if equal_count >= 3 then
            ---@cast earliest integer
            formatting_remove( earliest )
        end

        formatting_size = formatting_size + 1
        formatting_list[ formatting_size ] = node
    end

    local function push_marker()
        formatting_size = formatting_size + 1
        formatting_list[ formatting_size ] = MARKER
    end

    --- Reopens the formatting elements that were closed implicitly, `<p><b>x<p>y` makes `y` bold too.
    local function reconstruct()
        if formatting_size == 0 then
            return
        end

        local entry = formatting_list[ formatting_size ]
        if entry == MARKER or open[ entry ] then
            return
        end

        local index = formatting_size

        while index > 1 do
            local previous = formatting_list[ index - 1 ]
            if previous == MARKER or open[ previous ] then
                break
            end

            index = index - 1
        end

        for i = index, formatting_size, 1 do
            if stack_size > max_depth then
                return
            end

            local old = formatting_list[ i ]

            local clone = create_element( old.name, copy_attributes( old.attributes ) )
            insert_node( clone )
            push( clone )

            formatting_list[ i ] = clone
        end
    end

    ---@param name string
    local function any_other_end_tag( name )
        for i = stack_size, stack_base + 1, -1 do
            local node = stack[ i ]
            if node.name == name and foreign[ node ] == nil then
                generate_implied( name )

                while stack_size >= i do
                    pop()
                end

                return
            end

            if is_special( node ) then
                return
            end
        end
    end

    ---@param parent dreamwork.std.html.Node
    ---@param child dreamwork.std.html.Node
    local function append_child( parent, child )
        child.parent = parent
        parent[ #parent + 1 ] = child
    end

    --- The adoption agency algorithm, closes misnested formatting elements: `<b>1<i>2</b>3</i>` is `<b>1<i>2</i></b><i>3</i>`.
    ---
    ---@param subject string
    local function adoption( subject )
        local current = stack[ stack_size ]
        if current.name == subject and foreign[ current ] == nil and formatting_index( current ) == nil then
            pop()
            return
        end

        for _ = 1, 8, 1 do
            local entry_index

            for i = formatting_size, 1, -1 do
                local entry = formatting_list[ i ]
                if entry == MARKER then
                    break
                end

                if entry.name == subject then
                    entry_index = i
                    break
                end
            end

            if entry_index == nil then
                any_other_end_tag( subject )
                return
            end

            local element = formatting_list[ entry_index ]

            if not open[ element ] then
                formatting_remove( entry_index )
                return
            end

            if not node_in_scope( element ) then
                return
            end

            local element_position = stack_position( element )
            ---@cast element_position integer

            local block_position

            for i = element_position + 1, stack_size, 1 do
                if is_special( stack[ i ] ) then
                    block_position = i
                    break
                end
            end

            if block_position == nil then
                pop_until( element )

                local index = formatting_index( element )
                if index ~= nil then
                    formatting_remove( index )
                end

                return
            end

            local block = stack[ block_position ]
            local ancestor = stack[ element_position - 1 ]
            local bookmark = entry_index

            local last = block
            local node_position = block_position
            local inner = 0

            ::inner_loop::

            inner = inner + 1
            node_position = node_position - 1

            local node = stack[ node_position ]
            if node ~= element then
                local node_index = formatting_index( node )

                if inner > 3 and node_index ~= nil then
                    formatting_remove( node_index )

                    if node_index < bookmark then
                        bookmark = bookmark - 1
                    end

                    node_index = nil
                end

                if node_index == nil then
                    stack_remove( node_position )
                else
                    local clone = create_element( node.name, copy_attributes( node.attributes ) )

                    formatting_list[ node_index ] = clone
                    stack[ node_position ] = clone
                    open[ node ] = nil
                    open[ clone ] = true

                    if last == block then
                        bookmark = node_index + 1
                    end

                    detach( last )
                    append_child( clone, last )

                    last = clone
                end

                goto inner_loop
            end

            detach( last )

            if table_context[ ancestor.name ] and foreign[ ancestor ] == nil then
                local parent, index = foster_target()
                last.parent = parent
                insert_at( parent, index, last )
            else
                append_child( ancestor, last )
            end

            local clone = create_element( element.name, copy_attributes( element.attributes ) )

            for i = 1, #block, 1 do
                local child = block[ i ]
                clone[ i ] = child
                block[ i ] = nil

                if is_node( child ) then
                    child.parent = clone
                end
            end

            append_child( block, clone )

            local element_index = formatting_index( element )
            ---@cast element_index integer

            formatting_remove( element_index )

            if element_index < bookmark then
                bookmark = bookmark - 1
            end

            formatting_insert( bookmark, clone )

            stack_remove( stack_position( element ) --[[ @as integer ]] )
            stack_insert( (stack_position( block ) --[[ @as integer ]]) + 1, clone )
        end
    end

    ---@param node dreamwork.std.html.Node
    ---@return boolean
    local function is_integration_point( node )
        local namespace = foreign[ node ]
        if namespace == nil then
            return true
        elseif namespace == "svg" then
            return special_svg[ node.name ] == true
        end

        local name = node.name
        if name == "annotation-xml" then
            local attributes = node.attributes

            local encoding = attributes and (attributes.encoding or attributes.ENCODING)
            if encoding == nil then
                return false
            end

            encoding = string_lower( encoding )
            return encoding == "text/html" or encoding == "application/xhtml+xml"
        end

        -- text integration points
        return special_math[ name ] == true
    end

    --- Lowercases attribute names of HTML elements, the first of duplicate attributes wins.
    ---
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@return dreamwork.std.html.Attributes | nil
    local function html_attributes( attributes )
        if attributes == nil then
            return nil
        end

        local length = #attributes
        local changed = false

        for i = 1, length, 1 do
            if string_find( attributes[ i ], "%u" ) ~= nil then
                changed = true
                break
            end
        end

        if not changed then
            return attributes
        end

        local result, count = {}, 0

        for i = 1, length, 1 do
            local name = attributes[ i ]

            local lower = string_lower( name )
            if result[ lower ] == nil then
                count = count + 1
                result[ count ] = lower
                result[ lower ] = attributes[ name ]
            end
        end

        return result
    end

    ---@param node dreamwork.std.html.Node
    ---@param attributes dreamwork.std.html.Attributes | nil
    local function merge_attributes( node, attributes )
        if attributes == nil then
            return
        end

        local target = node.attributes
        if target == nil then
            node.attributes = attributes
            return
        end

        for i = 1, #attributes, 1 do
            local name = attributes[ i ]
            if target[ name ] == nil then
                target[ #target + 1 ] = name
                target[ name ] = attributes[ name ]
            end
        end
    end

    --- Returns the table insertion mode the parser is in, from the nearest table-related open element.
    ---
    ---@return nil | "cell" | "caption" | "colgroup" | "table"
    local function table_mode()
        if table_count == 0 then
            return nil
        end

        for i = stack_size, stack_base + 1, -1 do
            local node = stack[ i ]
            if foreign[ node ] == nil then
                local name = node.name
                if name == "td" or name == "th" then
                    return "cell"
                elseif name == "caption" then
                    return "caption"
                elseif name == "colgroup" then
                    return "colgroup"
                elseif table_context[ name ] then
                    return "table"
                elseif name == "html" or name == "body" or name == "template" then
                    return nil
                end
            end
        end

        return nil
    end

    ---@param context table<string, boolean>
    local function clear_to( context )
        while stack_size > stack_base do
            local node = stack[ stack_size ]
            if foreign[ node ] == nil and context[ node.name ] then
                return
            end

            pop()
        end
    end

    ---@param node dreamwork.std.html.Node
    local function open_marker( node )
        if open[ node ] then
            push_marker()
        end
    end

    --- Handles a start tag in a table, cell or caption.
    ---
    ---@param name string
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@param mode "cell" | "caption" | "colgroup" | "table"
    ---@return "handled" | "body" | "foster" | "again"
    local function table_start_tag( name, attributes, mode )
        if mode == "cell" or mode == "caption" then
            if not table_parts[ name ] then
                return "body"
            end

            -- closes the cell or the caption, then the tag is processed again
            generate_implied( nil )

            while stack_size > stack_base do
                local node_name = pop().name
                if node_name == "td" or node_name == "th" or node_name == "caption" then
                    break
                end
            end

            return "again"
        end

        if mode == "colgroup" then
            if name == "col" then
                insert_element( name, attributes, false )
                return "handled"
            end

            pop()
            return "again"
        end

        if name == "caption" then
            clear_to( context_table )
            open_marker( insert_element( name, attributes, true ) )
            return "handled"
        elseif name == "colgroup" then
            clear_to( context_table )
            insert_element( name, attributes, true )
            return "handled"
        elseif name == "col" then
            clear_to( context_table )
            insert_element( "colgroup", nil, true )
            insert_element( name, attributes, false )
            return "handled"
        elseif name == "tbody" or name == "thead" or name == "tfoot" then
            clear_to( context_table )
            insert_element( name, attributes, true )
            return "handled"
        elseif name == "tr" then
            clear_to( context_section )

            if stack[ stack_size ].name == "table" then
                insert_element( "tbody", nil, true )
            end

            insert_element( name, attributes, true )
            return "handled"
        elseif name == "td" or name == "th" then
            clear_to( context_row )

            if stack[ stack_size ].name ~= "tr" then
                if stack[ stack_size ].name == "table" then
                    insert_element( "tbody", nil, true )
                end

                insert_element( "tr", nil, true )
            end

            open_marker( insert_element( name, attributes, true ) )
            return "handled"
        elseif name == "table" then
            if in_scope( "table", "table" ) == nil then
                return "handled"
            end

            pop_until_name( "table" )
            return "again"
        elseif name == "style" or name == "script" or name == "template" then
            return "body"
        elseif name == "input" and attributes ~= nil and attributes.type ~= nil and string_lower( attributes.type ) == "hidden" then
            insert_element( name, attributes, false )
            return "handled"
        end

        if table_context[ stack[ stack_size ].name ] then
            return "foster"
        end

        return "body"
    end

    --- Handles a start tag with the "in body" rules.
    ---
    ---@param name string
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@return dreamwork.std.html.Node | nil node
    ---@return boolean | nil raw_kind `false` for raw text, `true` for escapable raw text, `nil` for markup.
    ---@return boolean | nil skip_newline
    local function body_start_tag( name, attributes )
        if name == "html" or name == "body" then
            for i = stack_base + 1, stack_size, 1 do
                local node = stack[ i ]
                if node.name == name and foreign[ node ] == nil then
                    merge_attributes( node, attributes )
                    return nil
                end
            end

            return insert_element( name, attributes, true )
        end

        if closes_p[ name ] then
            close_p()

            if headings[ name ] then
                local current = stack[ stack_size ]
                if headings[ current.name ] and foreign[ current ] == nil then
                    pop()
                end
            elseif name == "hr" then
                return insert_element( name, attributes, false )
            elseif name == "xmp" then
                reconstruct()
                return insert_element( name, attributes, false ), false
            elseif name == "plaintext" then
                return insert_element( name, attributes, false ), false
            end

            return insert_element( name, attributes, true ), nil, name == "pre" or name == "listing"
        end

        if name == "li" or name == "dd" or name == "dt" then
            for i = stack_size, stack_base + 1, -1 do
                local node = stack[ i ]
                local node_name = node.name

                if foreign[ node ] == nil and (node_name == name or (name ~= "li" and (node_name == "dd" or node_name == "dt"))) then
                    generate_implied( node_name )
                    pop_until( node )
                    break
                end

                if is_special( node ) and not (foreign[ node ] == nil and (node_name == "address" or node_name == "div" or node_name == "p")) then
                    break
                end
            end

            close_p()
            return insert_element( name, attributes, true )
        end

        if name == "button" then
            if in_scope( "button", nil ) ~= nil then
                generate_implied( nil )
                pop_until_name( "button" )
            end

            reconstruct()
            return insert_element( name, attributes, true )
        end

        if name == "a" then
            for i = formatting_size, 1, -1 do
                local entry = formatting_list[ i ]
                if entry == MARKER then
                    break
                end

                if entry.name == "a" then
                    adoption( "a" )

                    local index = formatting_index( entry )
                    if index ~= nil then
                        formatting_remove( index )
                    end

                    local position = stack_position( entry )
                    if position ~= nil then
                        stack_remove( position )
                    end

                    break
                end
            end
        elseif name == "nobr" then
            reconstruct()

            if in_scope( "nobr", nil ) ~= nil then
                adoption( "nobr" )
            end
        end

        if formatting[ name ] then
            reconstruct()

            local node = insert_element( name, attributes, true )
            if open[ node ] then
                formatting_push( node )
            end

            return node
        end

        if name == "applet" or name == "marquee" or name == "object" or name == "template" then
            if name ~= "template" then
                reconstruct()
            end

            local node = insert_element( name, attributes, true )
            open_marker( node )
            return node
        end

        if void_elements[ name ] then
            if name == "area" or name == "br" or name == "embed" or name == "img" or name == "keygen" or name == "wbr" or name == "input" then
                reconstruct()
            end

            return insert_element( name, attributes, false )
        end

        local raw_kind = raw_elements[ name ]
        if raw_kind ~= nil then
            if name == "iframe" or name == "noembed" then
                reconstruct()
            end

            return insert_element( name, attributes, false ), raw_kind, name == "textarea"
        end

        if name == "optgroup" or name == "option" then
            local current = stack[ stack_size ]
            if current.name == "option" and foreign[ current ] == nil then
                pop()
            end
        elseif name == "rb" or name == "rtc" then
            if in_scope( "ruby", nil ) ~= nil then
                generate_implied( nil )
            end
        elseif name == "rp" or name == "rt" then
            if in_scope( "ruby", nil ) ~= nil then
                generate_implied( "rtc" )
            end
        end

        if not table_parts[ name ] and name ~= "head" then
            reconstruct()
        end

        return insert_element( name, attributes, true )
    end

    --- Handles a start tag, `name` is lowercase, `tag_name` and the attribute names are as written.
    ---
    ---@param name string
    ---@param tag_name string
    ---@param attributes dreamwork.std.html.Attributes | nil
    ---@param self_closing boolean
    ---@return dreamwork.std.html.Node | nil node
    ---@return boolean | nil raw_kind
    ---@return boolean | nil skip_newline
    local function start_tag( name, tag_name, attributes, self_closing )
        local current = stack[ stack_size ]

        local namespace = foreign[ current ]
        if namespace ~= nil and not (is_integration_point( current ) and not (namespace == "math" and (name == "mglyph" or name == "malignmark"))) then
            if breakout[ name ] or (name == "font" and attributes ~= nil and (attributes.color ~= nil or attributes.face ~= nil or attributes.size ~= nil)) then
                while stack_size > stack_base do
                    local node = stack[ stack_size ]
                    if foreign[ node ] == nil or is_integration_point( node ) then
                        break
                    end

                    pop()
                end
            else
                local node = create_element( tag_name, attributes )

                if name == "svg" or name == "math" then
                    foreign[ node ] = name
                else
                    foreign[ node ] = namespace
                end

                insert_node( node )

                if not self_closing and stack_size <= max_depth then
                    push( node )
                end

                return node
            end
        end

        local is_foreign_root = name == "svg" or name == "math"

        if not is_foreign_root then
            attributes = html_attributes( attributes )
        end

        if name == "image" then
            name = "img"
        end

        ::again::

        local mode = table_mode()
        if mode ~= nil then
            local result = table_start_tag( name, attributes, mode )
            if result == "handled" then
                return nil
            elseif result == "again" then
                goto again
            end

            foster = result == "foster"
        end

        if is_foreign_root then
            reconstruct()

            local node = create_element( name, attributes )
            foreign[ node ] = name --[[@as "svg" | "math"]]
            insert_node( node )
            foster = false

            if not self_closing and stack_size <= max_depth then
                push( node )
            end

            return node
        end

        local node, raw_kind, skip_newline = body_start_tag( name, attributes )
        foster = false

        return node, raw_kind, skip_newline
    end

    ---@param name string The lowercase tag name.
    local function end_tag( name )
        local current = stack[ stack_size ]

        if foreign[ current ] ~= nil then
            for i = stack_size, stack_base + 1, -1 do
                local node = stack[ i ]
                if foreign[ node ] == nil then
                    break
                end

                if string_lower( node.name ) == name then
                    while stack_size >= i do
                        pop()
                    end

                    return
                end
            end
        end

        if name == "p" then
            if in_scope( "p", "button" ) == nil then
                -- a stray `</p>` is an empty paragraph
                reconstruct()
                insert_element( "p", nil, false )
                return
            end

            generate_implied( "p" )
            pop_until_name( "p" )
        elseif name == "li" then
            if in_scope( "li", "list" ) ~= nil then
                generate_implied( "li" )
                pop_until_name( "li" )
            end
        elseif name == "dd" or name == "dt" then
            if in_scope( name, nil ) ~= nil then
                generate_implied( name )
                pop_until_name( name )
            end
        elseif headings[ name ] then
            for i = stack_size, stack_base + 1, -1 do
                local node = stack[ i ]
                if foreign[ node ] == nil and headings[ node.name ] then
                    generate_implied( nil )

                    while stack_size > stack_base do
                        local popped = pop()
                        if headings[ popped.name ] and foreign[ popped ] == nil then
                            return
                        end
                    end

                    return
                end

                if is_boundary( node, nil ) then
                    return
                end
            end
        elseif name == "br" then
            -- `</br>` is a `<br>`
            reconstruct()
            insert_element( "br", nil, false )
        elseif formatting[ name ] then
            adoption( name )
        elseif name == "body" or name == "html" then
            -- the content after them still belongs to `body`
            return
        elseif table_context[ name ] or name == "caption" or name == "td" or name == "th" or name == "colgroup" then
            if in_scope( name, "table" ) ~= nil then
                if name == "td" or name == "th" or name == "caption" then
                    generate_implied( nil )
                end

                pop_until_name( name )
            end
        elseif special[ name ] then
            if in_scope( name, nil ) ~= nil then
                generate_implied( nil )
                pop_until_name( name )
            end
        else
            any_other_end_tag( name )
        end
    end

    ---@param text string
    local function add_text( text )
        local current = stack[ stack_size ]

        if stack_size == 1 then
            -- whitespace next to the root element is dropped
            if string_find( text, "[^ \t\n\f]" ) ~= nil then
                reconstruct()
                insert_text( text )
            end

            return
        end

        if foreign[ current ] ~= nil then
            insert_text( text )
            return
        end

        local name = current.name

        if table_count ~= 0 and (table_context[ name ] or name == "colgroup") then
            if string_find( text, "[^ \t\n\f]" ) == nil then
                insert_text( text )
                return
            end

            if name == "colgroup" then
                pop()
                add_text( text )
                return
            end

            foster = true
            reconstruct()
            insert_text( text )
            foster = false
            return
        end

        reconstruct()
        insert_text( text )
    end

    --- Adds text from the source, collapsing whitespace like a browser renders it when `collapse` is set.
    ---
    ---@param html_str string
    ---@param from integer
    ---@param to integer
    ---@param closing boolean Whether the next tag is an end tag.
    local function flush_text( html_str, from, to, closing )
        local text = string_sub( html_str, from, to )

        if collapse and preserve_count == 0 then
            local current = stack[ stack_size ]

            local first = string_find( text, "[^ \t\n\f]" )
            if first == nil then
                if stack_size == 1 or no_text[ current.name ] or string_find( text, "\n", 1, true ) ~= nil then
                    return
                end

                text = " "
            else
                local text_start, text_end = 1, #text

                -- indentation at the start and the end of an element
                if first ~= 1 and current[ 1 ] == nil then
                    local newline = string_find( text, "\n", 1, true )
                    if newline ~= nil and newline < first then
                        text_start = first
                    end
                end

                if closing then
                    local newline = string_find( text, "\n[ \t\n\f]*$" )
                    if newline ~= nil then
                        text_end = newline - 1
                    end
                end

                if text_start ~= 1 or text_end ~= #text then
                    text = string_sub( text, text_start, text_end )
                end

                if string_find( text, "[\t\n\f]" ) ~= nil or string_find( text, "  ", 1, true ) ~= nil then
                    text = string_gsub( text, "[ \t\n\f]+", " " )
                end
            end
        end

        text = decode_references( text, false )

        if text ~= "" then
            add_text( text )
        end
    end

    --- Finds the end tag of a raw text element, case-insensitive.
    ---
    ---@param html_lower string
    ---@param name string
    ---@param position integer
    ---@return integer | nil end_start
    local function find_raw_end( html_lower, name, position )
        local pattern = "</" .. name

        ::raw_loop::

        local end_start, end_name = string_find( html_lower, pattern, position, true )
        if end_start == nil then
            return nil
        end

        local uint8 = string_byte( html_lower, end_name + 1 )
        if uint8 == nil or uint8 == 0x2F --[[ / ]] or uint8 == 0x3E --[[ > ]] or html_space[ uint8 ] then
            return end_start
        end

        position = end_name + 1
        goto raw_loop
    end

    --- Releases the parser state and returns the result.
    ---
    ---@param result dreamwork.std.html.Node
    ---@return dreamwork.std.html.Node
    local function finish( result )
        stack, stack_size, stack_base = {}, 0, 1
        open, foreign = {}, {}
        formatting_list, formatting_size = {}, 0
        table_count, preserve_count, foster = 0, 0, false

        return result
    end

    --- Parses the markup into a new document, or into the context element (fragment parsing, its old children are kept).
    ---
    ---@param html_str string
    ---@param collapse_whitespace boolean
    ---@param depth_limit integer
    ---@param context dreamwork.std.html.Node | nil
    ---@return dreamwork.std.html.Node
    function parse( html_str, collapse_whitespace, depth_limit, context )
        collapse, max_depth = collapse_whitespace, depth_limit

        ---@type dreamwork.std.html.Node
        ---@diagnostic disable-next-line: missing-fields
        local document = setmetatable( { name = "#document" }, Node )
        push( document )

        local result = document

        if context ~= nil then
            local namespace = namespace_of( context )
            if namespace ~= nil and context.name ~= "foreignObject" then
                foreign[ context ] = namespace
            end

            push( context )
            stack_base = 2
            max_depth = max_depth + 1
            result = context
        end

        -- newlines are normalized before tokenization
        if string_find( html_str, "\r", 1, true ) ~= nil then
            html_str = string_gsub( string_gsub( html_str, "\r\n", "\n" ), "\r", "\n" )
        end

        local html_length = #html_str

        ---@type string | nil
        local html_lower

        local position = 1

        -- UTF-8 BOM
        if string_byte( html_str, 1 ) == 0xEF and string_byte( html_str, 2 ) == 0xBB and string_byte( html_str, 3 ) == 0xBF then
            position = 4
        end

        -- start of the pending text, a `<` that starts no markup is text too
        local text_start = position

        ::parse_loop::

        local tag_start = string_find( html_str, "<", position, true )
        if tag_start == nil then
            if text_start <= html_length then
                flush_text( html_str, text_start, html_length, true )
            end

            return finish( result )
        end

        local b1 = string_byte( html_str, tag_start + 1 )

        local is_markup = b1 == 0x21 --[[ ! ]] or b1 == 0x3F --[[ ? ]] or b1 == 0x2F --[[ / ]] or
            (b1 ~= nil and ((b1 >= 0x41 and b1 <= 0x5A) or (b1 >= 0x61 and b1 <= 0x7A)))

        if not is_markup then
            position = tag_start + 1
            goto parse_loop
        end

        if text_start < tag_start then
            flush_text( html_str, text_start, tag_start - 1, b1 == 0x2F --[[ / ]] )
        end

        do

            -- end of the markup, the parse continues after it
            local markup_end

            if b1 == 0x21 --[[ ! ]] then
                local b2, b3 = string_byte( html_str, tag_start + 2, tag_start + 3 )

                if b2 == 0x2D --[[ - ]] and b3 == 0x2D --[[ - ]] then
                    -- comment, `<!-->` and `<!--->` are empty comments, `--!>` ends one too
                    local b4, b5 = string_byte( html_str, tag_start + 4, tag_start + 5 )

                    if b4 == 0x3E --[[ > ]] then
                        markup_end = tag_start + 4
                    elseif b4 == 0x2D --[[ - ]] and b5 == 0x3E --[[ > ]] then
                        markup_end = tag_start + 5
                    else
                        local comment_start, comment_end = string_find( html_str, "-->", tag_start + 4, true )
                        local bang_start, bang_end = string_find( html_str, "--!>", tag_start + 4, true )

                        if bang_start ~= nil and (comment_start == nil or bang_start < comment_start) then
                            comment_end = bang_end
                        end

                        markup_end = comment_end or html_length
                    end
                else
                    html_lower = html_lower or string_lower( html_str )

                    if string_sub( html_lower, tag_start, tag_start + 8 ) == "<!doctype" then
                        local doctype_end = string_find( html_str, ">", tag_start + 9, true ) or (html_length + 1)
                        document.doctype = string_match( string_sub( html_str, tag_start + 9, doctype_end - 1 ), "^%s*(.-)%s*$" )
                        markup_end = doctype_end
                    elseif string_sub( html_str, tag_start, tag_start + 8 ) == "<![CDATA[" then
                        local cdata_start, cdata_end = string_find( html_str, "]]>", tag_start + 9, true )

                        -- CDATA is text in `svg` and `math`, a bogus comment otherwise
                        if foreign[ stack[ stack_size ] ] ~= nil then
                            local content = string_sub( html_str, tag_start + 9, (cdata_start or (html_length + 1)) - 1 )
                            if content ~= "" then
                                insert_text( content )
                            end

                            markup_end = cdata_end or html_length
                        else
                            markup_end = string_find( html_str, ">", tag_start + 2, true ) or html_length
                        end
                    else
                        -- bogus comment
                        markup_end = string_find( html_str, ">", tag_start + 2, true ) or html_length
                    end
                end
            elseif b1 == 0x3F --[[ ? ]] then
                -- processing instruction, a bogus comment in HTML
                markup_end = string_find( html_str, ">", tag_start + 2, true ) or html_length
            elseif b1 == 0x2F --[[ / ]] then
                local _, name_end, tag_name = string_find( html_str, "^(%a[^ \t\n\f/>]*)", tag_start + 2 )
                if name_end == nil then
                    -- `</>` is ignored, anything else is a bogus comment
                    markup_end = string_find( html_str, ">", tag_start + 2, true ) or html_length
                else
                    local tag_end = string_find( html_str, ">", name_end + 1, true )
                    if tag_end == nil then
                        -- the tag is not closed, it is dropped like in a browser
                        return finish( result )
                    end

                    markup_end = tag_end
                    end_tag( string_lower( tag_name ) )
                end
            else
                local _, name_end, tag_name = string_find( html_str, "^([^ \t\n\f/>]+)", tag_start + 1 )
                ---@cast name_end integer

                ---@type dreamwork.std.html.Attributes | nil
                local tag_attributes

                local self_closing = false
                local cursor = name_end + 1

                ::attribute_loop::

                local _, skip_end = string_find( html_str, "^[ \t\n\f/]*", cursor )
                self_closing = skip_end >= cursor and string_byte( html_str, skip_end ) == 0x2F --[[ / ]]
                cursor = skip_end + 1

                local uint8 = string_byte( html_str, cursor )
                if uint8 == nil then
                    return finish( result )
                end

                if uint8 ~= 0x3E --[[ > ]] then
                    local _, attribute_end, attribute_name = string_find( html_str, "^([^ \t\n\f/>][^ \t\n\f/>=]*)", cursor )
                    ---@cast attribute_end integer

                    local attribute_value_str = ""
                    cursor = attribute_end + 1

                    local _, equals_end = string_find( html_str, "^[ \t\n\f]*=[ \t\n\f]*", cursor )
                    if equals_end ~= nil then
                        cursor = equals_end + 1

                        local quote = string_byte( html_str, cursor )
                        if quote == 0x22 --[[ " ]] or quote == 0x27 --[[ ' ]] then
                            local value_end = string_find( html_str, quote == 0x22 and "\"" or "'", cursor + 1, true )
                            if value_end == nil then
                                return finish( result )
                            end

                            attribute_value_str = string_sub( html_str, cursor + 1, value_end - 1 )
                            cursor = value_end + 1
                        else
                            local _, value_end = string_find( html_str, "^[^ \t\n\f>]*", cursor )
                            attribute_value_str = string_sub( html_str, cursor, value_end )
                            cursor = value_end + 1
                        end

                        attribute_value_str = decode_references( attribute_value_str, true )
                    end

                    if tag_attributes == nil then
                        tag_attributes = { attribute_name, [ attribute_name ] = attribute_value_str }
                    elseif tag_attributes[ attribute_name ] == nil then
                        -- the first of duplicate attributes wins
                        tag_attributes[ #tag_attributes + 1 ] = attribute_name
                        tag_attributes[ attribute_name ] = attribute_value_str
                    end

                    goto attribute_loop
                end

                markup_end = cursor

                local name = string_lower( tag_name )
                local node, raw_kind, skip_newline = start_tag( name, tag_name, tag_attributes, self_closing )

                if raw_kind ~= nil then
                    ---@cast node dreamwork.std.html.Node
                    html_lower = html_lower or string_lower( html_str )

                    local content_start = markup_end + 1

                    -- a line break right after the start tag is not content
                    if skip_newline and string_byte( html_str, content_start ) == 0x0A --[[ \n ]] then
                        content_start = content_start + 1
                    end

                    local content_end
                    if name == "plaintext" then
                        content_end = html_length + 1
                        markup_end = html_length
                    else
                        content_end = find_raw_end( html_lower, name, content_start )
                        if content_end == nil then
                            content_end = html_length + 1
                            markup_end = html_length
                        else
                            markup_end = string_find( html_str, ">", content_end + 2, true ) or html_length
                        end
                    end

                    if content_end > content_start then
                        local content = string_sub( html_str, content_start, content_end - 1 )

                        if raw_kind then
                            content = decode_references( content, false )
                        end

                        if content ~= "" then
                            node[ 1 ] = content
                        end
                    end
                elseif skip_newline and string_byte( html_str, markup_end + 1 ) == 0x0A --[[ \n ]] then
                    markup_end = markup_end + 1
                end
            end

            position = markup_end + 1
            text_start = position
        end

        ---@diagnostic disable-next-line: missing-return
        goto parse_loop
    end

end

--- [SHARED AND MENU]
---
--- Parses HTML into a document node.
---
--- The parser is lenient like a browser and never fails: names are case-insensitive, attribute values may be unquoted or missing,
--- optional end tags (`p`, `li`, `td`, ...) are closed implicitly, misnested formatting elements are fixed (`<b>1<i>2</b>3</i>`),
--- `tbody` and `tr` are added in tables and misplaced table content is moved in front of the table.
--- Character references are decoded with the full WHATWG table, including the legacy ones without `;` (`&copy 2024`).
---
--- Not like a browser: missing `html`, `head` and `body` elements are not created, table parts outside of tables are kept,
--- comments and processing instructions are dropped, `script` content in `<!--` escapes is not special,
--- and `svg`/`math` tag and attribute names keep the case they are written in.
---
--- Elements deeper than `max_depth` are inserted, but their content goes next to them, like in browsers.
---
---@param html_str string The HTML to parse.
---@param options dreamwork.std.html.ParseOptions? The parse options.
---@return dreamwork.std.html.Node document The document node.
---@nodiscard
function html.parse( html_str, options )
    local collapse_whitespace, max_depth = false, MAX_DEPTH

    if options ~= nil then
        collapse_whitespace = options.collapse_whitespace == true
        max_depth = options.max_depth or MAX_DEPTH
    end

    return parse( html_str, collapse_whitespace, max_depth, nil )
end

--- [SHARED AND MENU]
---
--- Replaces the children of the node with the parsed markup, like `innerHTML` in the browser DOM.
---
--- The markup is parsed in the context of the node, e.g. raw text in `script` or rows in `tbody`.
---
---@param markup string The HTML.
---@return dreamwork.std.html.Node self The node itself, for chaining.
function Node:setInnerHTML( markup )
    self:clear()

    local name = self.name

    if name == "#document" then
        local document = parse( markup, false, MAX_DEPTH, nil )

        for i = 1, #document, 1 do
            local child = document[ i ]
            self[ i ] = child

            if is_node( child ) then
                child.parent = self
            end
        end

        self.doctype = document.doctype
        return self
    end

    local raw_kind = raw_elements[ name ]
    if raw_kind ~= nil and namespace_of( self ) == nil then
        if raw_kind then
            markup = decode_references( markup, false )
        end

        if markup ~= "" then
            self[ 1 ] = markup
        end

        return self
    end

    parse( markup, false, MAX_DEPTH, self )
    return self
end
