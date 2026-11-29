--  Uax29 -- extended grapheme cluster boundaries, per Unicode Annex #29.
--
--  This replaces the hand-written Is_Extender predicate that an earlier
--  version of the piece table used.  That approach was wrong in three ways
--  that no amount of care would have fixed, because they are not a matter
--  of listing more combining marks:
--
--    * emoji modifiers (skin tones) are Extend and must join leftwards;
--    * Hangul jamo compose by class (rules GB6..GB8), not by extension;
--    * Indic conjuncts need rule GB9c, which looks back past a virama for
--      a linker in the run to its left -- a *contextual* rule, not a
--      character property.
--
--  The last one is the reason the rules live in a state machine rather than
--  a pairwise predicate: GB9c, GB11 and GB12/GB13 all need left context
--  that a (left, right) pair cannot carry.

package Uax29 is

   type Boundary_Flags is array (Positive range <>) of Boolean;

   function Boundaries (Text : Wide_Wide_String) return Boundary_Flags
   with
     Post =>
       Boundaries'Result'First = Text'First
       and then Boundaries'Result'Last = Text'Last + 1;
   --  Result (I) is True when a grapheme cluster starts at Text (I).  The
   --  extra slot at Text'Last + 1 is the end-of-text boundary (rule GB2),
   --  and is the only element for empty text.
   --
   --  This is the primitive: one left-to-right pass, so segmenting a whole
   --  line costs one call.  Callers that move a cursor should cache these
   --  flags per line rather than calling the two functions below per
   --  keystroke -- clusters never span a line break, so a line is always a
   --  safe window to segment independently.

   function Cluster_Count (Text : Wide_Wide_String) return Natural;

   function Next_Boundary
     (Text : Wide_Wide_String; From : Positive) return Positive
   with
     Pre  => From in Text'First .. Text'Last + 1,
     Post => Next_Boundary'Result > From or else From > Text'Last;

   function Previous_Boundary
     (Text : Wide_Wide_String; From : Positive) return Positive
   with
     Pre  => From in Text'First .. Text'Last + 1,
     Post => Previous_Boundary'Result <= From;

end Uax29;
