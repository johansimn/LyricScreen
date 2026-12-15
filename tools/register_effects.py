"""Registers the Visualizers family (EffectsStyle) in a LyricScreen tree. Idempotent."""
import sys, re
root = sys.argv[1]
KINDS = [("aurora","Aurora","Northern lights in the album's colours, surging on every sung word.", ["#04121A","#0E3B4A","#5FE3B5"]),
         ("ink","Ink","Each word blooms as a drop of ink that bleeds into the page.", ["#0E0C12","#2A2430","#E8584A"]),
         ("neon","Neon","Glass tubes bent into the words, striking on with a flicker as they're sung.", ["#0A0710","#1C1230","#FF3FA4"]),
         ("matrix","Dot Matrix","A departures board of LEDs that flips to each new line.", ["#0A0A08","#1A1810","#FFB020"]),
         ("vinyl","Vinyl","The lyrics ride a record's groove and light as they pass under the needle.", ["#120E0C","#2B211B","#D9A066"]),
         ("stardust","Stardust","Words condense out of drifting dust and blow away after.", ["#05061A","#191B45","#9DB4FF"]),
         ("prism","Prism","Each word waits split into spectrum and converges into white light when sung.", ["#07070C","#16182A","#7FE7FF"]),
         ("rain","Rain","Lyrics wiped onto a fogged window while the rain runs down.", ["#0B1218","#1C2A35","#8FB7CF"]),
         ("orbit","Orbit","The words ride a tilted ring that turns each one to the front as it's sung.", ["#0B0814","#24163C","#FFB86B"]),
         ("scope","Scope","An oscilloscope beam sweeps the line and traces every word's waveform.", ["#020A06","#0B2216","#4DFF9A"]),
         ("liquidGlass","Liquid Glass","A liquid-glass lens glides from word to word, magnifying each one as it lights.", ["#0B1020","#1E2A52","#78C8FF"]),
         ("halo","Halo","Living ribbons of coloured light circle each word as it's sung.", ["#070617","#1D1446","#FF7AD9"]),
         ("spatial","Spatial","Glass word tiles float on a shelf and the sung word lifts into focus.", ["#07111C","#14283E","#7DDAFF"])]

def patch(path, fn):
    s = open(path).read(); n = fn(s)
    if n != s: open(path, 'w').write(n); print("patched", path)

def settings(s):
    if "case aurora" in s: return s
    s = s.replace("    case messages, money, map, japanMap, notifications\n",
                  "    case messages, money, map, japanMap, notifications\n    case " + ", ".join(k for k,_,_,_ in KINDS) + "\n", 1)
    s = s.replace('        case .notifications: return "Notifications"\n',
                  '        case .notifications: return "Notifications"\n' + "".join(f'        case .{k}: return "{t}"\n' for k,t,_,_ in KINDS), 1)
    s = re.sub(r'(        case \.messages, \.money, \.map, \.japanMap, \.notifications: return "Phone Screens"\n)',
               lambda m: m.group(1) + "        case " + ", ".join("."+k for k,_,_,_ in KINDS) + ': return "Visualizers"\n', s, count=1)
    s = re.sub(r'(        case \.notifications: return "Lines arrive as notifications[^\n]*\n)',
               lambda m: m.group(1) + "".join(f'        case .{k}: return "{b}"\n' for k,_,b,_ in KINDS), s, count=1)
    return s

def stage(s):
    if "case effect(" in s: return s
    s = s.replace("    case notifications(NotificationsStyle.Prepared)\n", "    case notifications(NotificationsStyle.Prepared)\n    case effect(EffectLayout)\n", 1)
    s = s.replace("        case .notifications: return .notifications(NotificationsStyle().prepare(tl, env: env))\n",
                  "        case .notifications: return .notifications(NotificationsStyle().prepare(tl, env: env))\n"
                  "        case " + ", ".join("."+k for k,_,_,_ in KINDS) + ":\n"
                  "            return .effect(EffectsStyle(kind: EffectKind(rawValue: id.rawValue)!).prepare(tl, env: env))\n", 1)
    s = s.replace("        case .notifications(let p): return NotificationsStyle().demand(p, at: t, env: env)\n",
                  "        case .notifications(let p): return NotificationsStyle().demand(p, at: t, env: env)\n"
                  "        case .effect(let p): return EffectsStyle(kind: p.kind).demand(p, at: t, env: env)\n", 1)
    s = s.replace("        case .notifications(let p): NotificationsStyle().view(p, at: t, env: env)\n",
                  "        case .notifications(let p): NotificationsStyle().view(p, at: t, env: env)\n"
                  "        case .effect(let p): EffectsStyle(kind: p.kind).view(p, at: t, env: env)\n", 1)
    return s

def preview(s):
    if "case .aurora:" in s: return s
    anchor = re.search(r'        case \.notifications: return \[c\("[^\n]*\n', s)
    add = "".join(f'        case .{k}: return [c("{a}"), c("{b}"), c("{c}")]\n' for k,_,_,(a,b,c) in KINDS)
    return s[:anchor.end()] + add + s[anchor.end():]

patch(root + "/Sources/Core/Settings.swift", settings)
patch(root + "/Sources/Render/Stage.swift", stage)
patch(root + "/Sources/UI/StagePreview.swift", preview)
