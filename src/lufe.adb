with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
with Ada.Text_IO; use Ada.Text_IO;

with Uax29_Tables;
with Utf8_Piece_Tables; use Utf8_Piece_Tables;

procedure Lufe is

   package WW renames Ada.Strings.UTF_Encoding.Wide_Wide_Strings;

   function C (V : Natural) return Wide_Wide_Character
   is (Wide_Wide_Character'Val (V));

   ZWJ : constant Wide_Wide_Character := C (16#200D#);
   CR  : constant Wide_Wide_Character := C (13);
   LF  : constant Wide_Wide_Character := C (10);

   Failures : Natural := 0;

   procedure Check (Label : String; Got, Want : Integer) is
   begin
      if Got /= Want then
         Failures := @ + 1;
         Put_Line
           ("  FAIL " & Label & ": got" & Got'Image & " want" & Want'Image);
      end if;
   end Check;

   procedure Check_Text (Label : String; Got, Want : String) is
   begin
      if Got /= Want then
         Failures := @ + 1;
         Put_Line
           ("  FAIL " & Label & ": got """ & Got & """ want """ & Want & """");
      end if;
   end Check_Text;

   --  One cluster of text, measured every way the editor might ask.
   procedure Report
     (Label : String; Text : Wide_Wide_String; Want_Clusters : Positive)
   is
      T : Table := Of_UTF_8 (WW.Encode (Text));
   begin
      Put_Line ("  " & Label);
      Put_Line
        ("      """
         & To_UTF_8 (T)
         & """   "
         & Length (T)'Image
         & " cp,"
         & Byte_Length (T)'Image
         & " bytes,"
         & Cluster_Count (T)'Image
         & " cluster(s)");
      Check (Label & " clusters", Cluster_Count (T), Want_Clusters);
      --  One cluster means one keystroke moves all the way across it.
      if Want_Clusters = 1 then
         Check (Label & " next", Next_Cluster (T, 1), Length (T) + 1);
         Check (Label & " prev", Previous_Cluster (T, Length (T) + 1), 1);
      end if;
   end Report;

begin
   Put_Line
     ("the three cases the hand-written rules got wrong"
      & "   (UCD "
      & Uax29_Tables.Unicode_Version
      & ")");
   New_Line;
   Report ("emoji + skin tone modifier", C (16#1F44D#) & C (16#1F3FB#), 1);
   Report ("Hangul jamo L V T", C (16#1100#) & C (16#1161#) & C (16#11A8#), 1);
   Report
     ("Devanagari ka virama ssa",
      C (16#0915#) & C (16#094D#) & C (16#0937#),
      1);

   New_Line;
   Put_Line ("still right about the cases it already handled");
   New_Line;
   Report ("e + combining acute", "e" & C (16#0301#), 1);
   Report
     ("ZWJ family",
      C (16#1F468#) & ZWJ & C (16#1F469#) & ZWJ & C (16#1F467#),
      1);
   Report ("flag (regional indicator pair)", C (16#1F1EF#) & C (16#1F1F5#), 1);
   Report
     ("three regional indicators",
      C (16#1F1EF#) & C (16#1F1F5#) & C (16#1F1E8#),
      2);
   Report ("keycap sequence", C (16#0023#) & C (16#FE0F#) & C (16#20E3#), 1);
   Report ("bare virama then consonant", C (16#094D#) & C (16#0915#), 1);

   ------------------------------------------------------------------------
   New_Line;
   Put_Line ("lines, and a cursor crossing them");
   New_Line;
   declare
      --  Three lines, the middle one holding multi-byte text, and a CRLF
      --  terminator on the first so the pair must stay together.
      Text  : constant Wide_Wide_String :=
        "ab" & CR & LF & "x" & C (16#00E9#) & "y" & LF & "z";
      T     : Table := Of_UTF_8 (WW.Encode (Text));
      First : Positive;
      Last  : Natural;
   begin
      Put_Line ("      " & Describe (T));
      --  a b CR LF x e-acute y LF z  =  9 code points, 10 bytes
      Check ("lines", Line_Count (T), 3);
      Check ("code points", Length (T), 9);
      Check ("bytes", Byte_Length (T), 10);

      Line_Bounds (T, 1, First, Last);
      Check ("line 1 first", First, 1);
      Check ("line 1 last", Last, 4);          --  includes CR LF
      Line_Bounds (T, 6, First, Last);
      Check ("line 2 first", First, 5);
      Check ("line 2 last", Last, 8);          --  includes LF
      Line_Bounds (T, 9, First, Last);
      Check ("line 3 first", First, 9);
      Check ("line 3 last", Last, 9);

      --  CR LF is one cluster, so stepping right from the CR lands past
      --  the LF rather than between them.
      Check ("over CRLF", Next_Cluster (T, 3), 5);
      Check ("back over CRLF", Previous_Cluster (T, 5), 3);
      --  And a cursor walks the whole buffer in cluster steps.
      declare
         Steps  : Natural := 0;
         At_Pos : Positive := 1;
      begin
         while At_Pos <= Length (T) loop
            At_Pos := Next_Cluster (T, At_Pos);
            Steps := @ + 1;
         end loop;
         Check ("steps across buffer", Steps, Cluster_Count (T));
         --  a, b, CRLF, x, e-acute, y, LF, z
         Check ("cluster count", Cluster_Count (T), 8);
      end;
   end;

   ------------------------------------------------------------------------
   New_Line;
   Put_Line ("backspace: one cluster, not one code point");
   New_Line;
   declare
      T      : Table :=
        Of_UTF_8 (WW.Encode ("ok " & C (16#1F44D#) & C (16#1F3FB#)));
      Cursor : Positive := Length (T) + 1;
      Target : constant Positive := Previous_Cluster (T, Cursor);
   begin
      Put_Line ("      before: """ & To_UTF_8 (T) & """");
      Delete (T, Target, Cursor - Target);
      Put_Line ("      after:  """ & To_UTF_8 (T) & """");
      Check_Text ("whole emoji removed", To_UTF_8 (T), "ok ");
      Undo (T);
      Check ("undo restores", Length (T), 5);
   end;

   ------------------------------------------------------------------------
   New_Line;
   Put_Line ("editing regressions");
   New_Line;
   declare
      Greeting : constant Wide_Wide_String :=
        "h" & C (16#00E9#) & "llo w" & C (16#00F6#) & "rld";
      Nihongo  : constant Wide_Wide_String :=
        C (16#65E5#) & C (16#672C#) & C (16#8A9E#);
      T        : Table := Of_UTF_8 (WW.Encode (Greeting));
   begin
      Check ("cp", Length (T), 11);
      Check ("bytes", Byte_Length (T), 13);
      Insert (T, 7, Nihongo);
      Check ("cp after insert", Length (T), 14);
      Check ("bytes after insert", Byte_Length (T), 22);
      Insert (T, 2, "[");
      Insert (T, 4, "]");
      Check_Text
        ("split across a 2-byte character",
         To_UTF_8 (T),
         WW.Encode
           ("h["
            & C (16#00E9#)
            & "]llo "
            & Nihongo
            & "w"
            & C (16#00F6#)
            & "rld"));
      Check ("slice", Slice (T, 2, 4)'Length, 3);
      Check_Text
        ("slice content", WW.Encode (Slice (T, 5, 7)), WW.Encode ("llo"));
      while Can_Undo (T) loop
         Undo (T);
      end loop;
      Check_Text ("undo all", To_UTF_8 (T), WW.Encode (Greeting));
      Check ("one piece again", Piece_Count (T), 1);
      Check ("lines restored", Line_Count (T), 1);
   end;

   New_Line;
   if Failures = 0 then
      Put_Line ("all checks passed");
   else
      Put_Line (Failures'Image & " check(s) failed");
   end if;
end Lufe;
