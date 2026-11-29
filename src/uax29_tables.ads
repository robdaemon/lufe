--  Uax29_Tables -- generated, do not edit.
--
--  Source: Unicode Character Database 18.0.0
--    auxiliary/GraphemeBreakProperty.txt   (Grapheme_Cluster_Break)
--    emoji/emoji-data.txt                  (Extended_Pictographic)
--    DerivedCoreProperties.txt             (Indic_Conjunct_Break)
--
--  Regenerate with gen_tables.py rather than editing by hand.  The whole
--  point of this file is that nobody types these ranges from memory.

package Uax29_Tables is

   Unicode_Version : constant String := "18.0.0";

   --  Grapheme_Cluster_Break property values.  "Other" is the UCD's XX.
   type Break_Class is
     (Other,
      CR,
      LF,
      Control,
      Extend,
      ZWJ,
      Regional_Indicator,
      Prepend,
      Spacing_Mark,
      L,
      V,
      T,
      LV,
      LVT);

   --  Indic_Conjunct_Break, needed by rule GB9c.
   type Conjunct_Class is (None, Extender, Linker, Consonant);
   --  Extender is the UCD's InCB=Extend, renamed so it does not collide
   --  with Break_Class's Extend literal.

   function Class_Of (C : Wide_Wide_Character) return Break_Class;

   function Conjunct_Of (C : Wide_Wide_Character) return Conjunct_Class;

   function Is_Extended_Pictographic (C : Wide_Wide_Character) return Boolean;

end Uax29_Tables;
