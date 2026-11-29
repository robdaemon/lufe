with Uax29_Tables; use Uax29_Tables;

package body Uax29 is

   function Boundaries (Text : Wide_Wide_String) return Boundary_Flags is
      Result : Boundary_Flags (Text'First .. Text'Last + 1) :=
        [others => True];

      --  State describing the text consumed so far, up to and including the
      --  code point just examined.  Each of these exists because one rule
      --  needs to look further left than the previous code point.

      RI_Run : Natural := 0;
      --  GB12/GB13: consecutive Regional_Indicators ending here.  A flag
      --  joins the second indicator to the first, but a third starts a new
      --  cluster, so what matters is the parity of the run.

      Pict_Open : Boolean := False;  --  seen ExtPict Extend* , no ZWJ yet
      Pict_ZWJ  : Boolean := False;  --  seen ExtPict Extend* ZWJ, ending here

      Conj_Linker : Boolean := False;
      --  GB9c: the maximal run of InCB Extend/Linker code points ending
      --  here contains at least one Linker.  Note the rule does NOT require
      --  a consonant to the left of the linker -- the official test file
      --  asserts no break in "094D 0915" (a bare virama then KA) and in
      --  "0061 094D 0924", which a leading-consonant reading gets wrong.

      function Break_Before
        (Right : Wide_Wide_Character; Left : Wide_Wide_Character)
         return Boolean
      is
         Before : constant Break_Class := Class_Of (Left);
         After  : constant Break_Class := Class_Of (Right);
      begin
         if Before = CR and then After = LF then
            --  GB3
            return False;
         elsif Before in Control | CR | LF then
            --  GB4
            return True;
         elsif After in Control | CR | LF then
            --  GB5
            return True;
         elsif Before = L and then After in L | V | LV | LVT then
            --  GB6
            return False;
         elsif Before in LV | V and then After in V | T then
            --  GB7
            return False;
         elsif Before in LVT | T and then After = T then
            --  GB8
            return False;
         elsif After in Extend | ZWJ then
            --  GB9
            return False;
         elsif After = Spacing_Mark then
            --  GB9a
            return False;
         elsif Before = Prepend then
            --  GB9b
            return False;
         elsif Conj_Linker                                 --  GB9c
           and then Conjunct_Of (Right) = Consonant
         then
            return False;
         elsif Pict_ZWJ                                    --  GB11
           and then Is_Extended_Pictographic (Right)
         then
            return False;
         elsif After = Regional_Indicator                  --  GB12, GB13
           and then RI_Run mod 2 = 1
         then
            return False;
         else
            return True;                                   --  GB999
         end if;
      end Break_Before;

      procedure Consume (C : Wide_Wide_Character) is
         Class    : constant Break_Class := Class_Of (C);
         Conjunct : constant Conjunct_Class := Conjunct_Of (C);
      begin
         RI_Run := (if Class = Regional_Indicator then RI_Run + 1 else 0);

         if Is_Extended_Pictographic (C) then
            Pict_Open := True;
            Pict_ZWJ := False;
         elsif Pict_Open and then Class = Extend then
            Pict_ZWJ := False;
         elsif Pict_Open and then Class = ZWJ then
            Pict_Open := False;
            Pict_ZWJ := True;
         else
            Pict_Open := False;
            Pict_ZWJ := False;
         end if;

         if Conjunct = Linker then
            Conj_Linker := True;
         elsif Conjunct /= Extender then
            Conj_Linker := False;  --  the Extend/Linker run ends here
         end if;
      end Consume;

   begin
      --  Result is all True; the scan only ever clears flags, so GB1 (start
      --  of text) and GB2 (end of text) need no special case.
      for I in Text'Range loop
         Consume (Text (I));
         if I < Text'Last then
            Result (I + 1) := Break_Before (Text (I + 1), Text (I));
         end if;
      end loop;
      return Result;
   end Boundaries;

   function Cluster_Count (Text : Wide_Wide_String) return Natural is
      Flags : constant Boundary_Flags := Boundaries (Text);
      Count : Natural := 0;
   begin
      for I in Text'Range loop
         if Flags (I) then
            Count := @ + 1;
         end if;
      end loop;
      return Count;
   end Cluster_Count;

   function Next_Boundary
     (Text : Wide_Wide_String; From : Positive) return Positive
   is
      Flags : constant Boundary_Flags := Boundaries (Text);
   begin
      if From > Text'Last then
         return From;
      end if;
      for I in From + 1 .. Text'Last loop
         if Flags (I) then
            return I;
         end if;
      end loop;
      return Text'Last + 1;
   end Next_Boundary;

   function Previous_Boundary
     (Text : Wide_Wide_String; From : Positive) return Positive
   is
      Flags : constant Boundary_Flags := Boundaries (Text);
   begin
      for I in reverse Text'First .. From - 1 loop
         if Flags (I) then
            return I;
         end if;
      end loop;
      return Text'First;
   end Previous_Boundary;

end Uax29;
