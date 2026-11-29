#!/usr/bin/env python3
"""Generate Ada UAX #29 property tables from the Unicode Character Database."""
import re, sys, textwrap

UCD = "./"
LINE = re.compile(r"^([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+))?\s*;\s*([A-Za-z_]+)")
INCB = re.compile(r"^([0-9A-Fa-f]+)(?:\.\.([0-9A-Fa-f]+))?\s*;\s*InCB;\s*([A-Za-z_]+)")

def parse(path, pattern, keep=None):
    out = []
    for raw in open(f"{UCD}/{path}", encoding="utf-8"):
        line = raw.split("#")[0].strip() if path != "emoji-data.txt" else raw
        m = pattern.match(raw.strip())
        if not m:
            continue
        lo = int(m.group(1), 16)
        hi = int(m.group(2), 16) if m.group(2) else lo
        val = m.group(3)
        if keep and val not in keep:
            continue
        out.append((lo, hi, val))
    return out

def merge(ranges):
    """Sort and coalesce adjacent ranges carrying the same value."""
    ranges.sort()
    out = []
    for lo, hi, val in ranges:
        if out and out[-1][2] == val and lo == out[-1][1] + 1:
            out[-1] = (out[-1][0], hi, val)
        else:
            out.append((lo, hi, val))
    return out

# Grapheme_Cluster_Break -> Ada enumeration literal
GCB = {"CR": "CR", "LF": "LF", "Control": "Control", "Extend": "Extend",
       "ZWJ": "ZWJ", "Regional_Indicator": "Regional_Indicator",
       "Prepend": "Prepend", "SpacingMark": "Spacing_Mark",
       "L": "L", "V": "V", "T": "T", "LV": "LV", "LVT": "LVT"}

gcb = merge([(lo, hi, GCB[v]) for lo, hi, v in
             parse("GraphemeBreakProperty.txt", LINE, GCB)])
pict = merge([(lo, hi, "True") for lo, hi, v in
              parse("emoji-data.txt", LINE, {"Extended_Pictographic"})])
incb = merge([(lo, hi, v) for lo, hi, v in
              parse("DerivedCoreProperties.txt", INCB,
                    {"Linker", "Consonant", "Extend"})])
incb = [(lo, hi, "Extender" if v == "Extend" else v) for lo, hi, v in incb]

version = "unknown"
for raw in open(f"{UCD}/GraphemeBreakProperty.txt", encoding="utf-8"):
    m = re.search(r"GraphemeBreakProperty-([0-9.]+)\.txt", raw)
    if m:
        version = m.group(1).rstrip(".")
        break

def emit_plain(entries):
    sep = ",\n      "
    return "      " + sep.join(f"(16#{lo:05X}#, 16#{hi:05X}#)" for lo, hi, _ in entries)

def emit(entries, value_width):
    rows = [f"({lo:#08x}, {hi:#08x}, {v})".replace("0x", "16#").replace(",", ",", 1)
            for lo, hi, v in entries]
    rows = [f"(16#{lo:05X}#, 16#{hi:05X}#, {v:<{value_width}})"
            for lo, hi, v in entries]
    body = ",\n      ".join(rows)
    return "      " + body

spec = f'''--  Uax29_Tables -- generated, do not edit.
--
--  Source: Unicode Character Database {version}
--    auxiliary/GraphemeBreakProperty.txt   (Grapheme_Cluster_Break)
--    emoji/emoji-data.txt                  (Extended_Pictographic)
--    DerivedCoreProperties.txt             (Indic_Conjunct_Break)
--
--  Regenerate with gen_tables.py rather than editing by hand.  The whole
--  point of this file is that nobody types these ranges from memory.

package Uax29_Tables is

   Unicode_Version : constant String := "{version}";

   --  Grapheme_Cluster_Break property values.  "Other" is the UCD's XX.
   type Break_Class is
     (Other, CR, LF, Control, Extend, ZWJ, Regional_Indicator,
      Prepend, Spacing_Mark, L, V, T, LV, LVT);

   --  Indic_Conjunct_Break, needed by rule GB9c.
   type Conjunct_Class is (None, Extender, Linker, Consonant);
   --  Extender is the UCD's InCB=Extend, renamed so it does not collide
   --  with Break_Class's Extend literal.

   function Class_Of (C : Wide_Wide_Character) return Break_Class;

   function Conjunct_Of (C : Wide_Wide_Character) return Conjunct_Class;

   function Is_Extended_Pictographic (C : Wide_Wide_Character) return Boolean;

end Uax29_Tables;
'''

body = f'''--  Uax29_Tables -- generated from UCD {version}, do not edit.

package body Uax29_Tables is

   subtype Code_Point is Natural range 0 .. 16#10FFFF#;

   type Break_Range is record
      Low, High : Code_Point;
      Value     : Break_Class;
   end record;

   type Conjunct_Range is record
      Low, High : Code_Point;
      Value     : Conjunct_Class;
   end record;

   type Plain_Range is record
      Low, High : Code_Point;
   end record;

   Break_Table : constant array (Positive range <>) of Break_Range :=
     [
{emit(gcb, 18)}];

   Conjunct_Table : constant array (Positive range <>) of Conjunct_Range :=
     [
{emit(incb, 9)}];

   Pictographic_Table : constant array (Positive range <>) of Plain_Range :=
     [
{emit_plain(pict)}];

   --  A code point belongs to at most one range in each table, and the
   --  tables are sorted, so every lookup is a binary search.

   function Class_Of (C : Wide_Wide_Character) return Break_Class is
      Value : constant Natural := Wide_Wide_Character'Pos (C);
      Low   : Positive := Break_Table'First;
      High  : Natural  := Break_Table'Last;
   begin
      if Value > Code_Point'Last then
         return Other;
      end if;
      while Low <= High loop
         declare
            Middle : constant Positive := Low + (High - Low) / 2;
         begin
            if Value < Break_Table (Middle).Low then
               High := Middle - 1;
            elsif Value > Break_Table (Middle).High then
               Low := Middle + 1;
            else
               return Break_Table (Middle).Value;
            end if;
         end;
      end loop;
      return Other;
   end Class_Of;

   function Conjunct_Of (C : Wide_Wide_Character) return Conjunct_Class is
      Value : constant Natural := Wide_Wide_Character'Pos (C);
      Low   : Positive := Conjunct_Table'First;
      High  : Natural  := Conjunct_Table'Last;
   begin
      if Value > Code_Point'Last then
         return None;
      end if;
      while Low <= High loop
         declare
            Middle : constant Positive := Low + (High - Low) / 2;
         begin
            if Value < Conjunct_Table (Middle).Low then
               High := Middle - 1;
            elsif Value > Conjunct_Table (Middle).High then
               Low := Middle + 1;
            else
               return Conjunct_Table (Middle).Value;
            end if;
         end;
      end loop;
      return None;
   end Conjunct_Of;

   function Is_Extended_Pictographic (C : Wide_Wide_Character) return Boolean
   is
      Value : constant Natural := Wide_Wide_Character'Pos (C);
      Low   : Positive := Pictographic_Table'First;
      High  : Natural  := Pictographic_Table'Last;
   begin
      if Value > Code_Point'Last then
         return False;
      end if;
      while Low <= High loop
         declare
            Middle : constant Positive := Low + (High - Low) / 2;
         begin
            if Value < Pictographic_Table (Middle).Low then
               High := Middle - 1;
            elsif Value > Pictographic_Table (Middle).High then
               Low := Middle + 1;
            else
               return True;
            end if;
         end;
      end loop;
      return False;
   end Is_Extended_Pictographic;

end Uax29_Tables;
'''

open("uax29_tables.ads", "w").write(spec)
open("uax29_tables.adb", "w").write(body)
print(f"UCD {version}: {len(gcb)} break ranges, {len(incb)} conjunct ranges, "
      f"{len(pict)} pictographic ranges")
