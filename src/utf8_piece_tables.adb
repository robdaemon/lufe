with Ada.Strings.Fixed;
with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
with Uax29;

package body Utf8_Piece_Tables is

   package WW renames Ada.Strings.UTF_Encoding.Wide_Wide_Strings;

   LF_Byte : constant Character := Character'Val (10);

   function Decoded (Line : UTF_8_String) return Wide_Wide_String
   is (WW.Decode (Line));

   ---------------------------------------------------------------------------
   --  UTF-8 at the byte level.  Character'Pos yields an Integer and Ada has
   --  no bit operations on Integer, so this goes through a modular type.
   ---------------------------------------------------------------------------

   type Byte is mod 2 ** 8;

   function To_Byte (C : Character) return Byte
   is (Byte (Character'Pos (C)));

   function Is_Continuation (C : Character) return Boolean
   is ((To_Byte (C) and 2#1100_0000#) = 2#1000_0000#);

   function Sequence_Length (Lead : Character) return Natural is
      B : constant Byte := To_Byte (Lead);
   begin
      if B < 2#1000_0000# then
         return 1;
      elsif (B and 2#1110_0000#) = 2#1100_0000# then
         return 2;
      elsif (B and 2#1111_0000#) = 2#1110_0000# then
         return 3;
      elsif (B and 2#1111_1000#) = 2#1111_0000# then
         return 4;
      else
         return 0;
      end if;
   end Sequence_Length;

   function First_Invalid_Byte (Item : UTF_8_String) return Natural is
      Mask : constant array (1 .. 4) of Byte :=
        [2#0111_1111#, 2#0001_1111#, 2#0000_1111#, 2#0000_0111#];
      I    : Integer := Item'First;
      N    : Natural;
   begin
      while I <= Item'Last loop
         N := Sequence_Length (Item (I));
         if N = 0 or else I + N - 1 > Item'Last then
            return I;
         end if;
         for K in I + 1 .. I + N - 1 loop
            if not Is_Continuation (Item (K)) then
               return I;
            end if;
         end loop;
         declare
            Code : Natural := Natural (To_Byte (Item (I)) and Mask (N));
         begin
            for K in I + 1 .. I + N - 1 loop
               Code := @ * 64 + Natural (To_Byte (Item (K)) and 2#0011_1111#);
            end loop;
            if Code > 16#10_FFFF#
              or else Code in 16#D800# .. 16#DFFF#
              or else (N = 2 and then Code < 16#80#)
              or else (N = 3 and then Code < 16#800#)
              or else (N = 4 and then Code < 16#1_0000#)
            then
               return I;
            end if;
         end;
         I := @ + N;
      end loop;
      return 0;
   end First_Invalid_Byte;

   function Count_Code_Points (S : String) return Natural is
      N : Natural := 0;
   begin
      for C of S loop
         if not Is_Continuation (C) then
            N := @ + 1;
         end if;
      end loop;
      return N;
   end Count_Code_Points;

   --  Byte 16#0A# can only ever be U+000A: in UTF-8 every byte of a
   --  multi-byte sequence has its high bit set, so an ASCII byte is never
   --  part of one.  Counting line breaks is therefore a byte scan.
   function Count_Newlines (S : String) return Natural is
      N : Natural := 0;
   begin
      for C of S loop
         if C = LF_Byte then
            N := @ + 1;
         end if;
      end loop;
      return N;
   end Count_Newlines;

   ---------------------------------------------------------------------------
   --  Reading buffers and pieces
   ---------------------------------------------------------------------------

   function Buffer_Slice
     (T : Table; Source : Buffer_Kind; First, Last : Natural)
      return UTF_8_String
   is (if Last < First
       then ""
       else
         (case Source is
            when Original => SU.Slice (T.Original, First, Last),
            when Added    => SU.Slice (T.Added, First, Last)));

   function Byte_At
     (T : Table; Source : Buffer_Kind; Index : Positive) return Character
   is (case Source is
         when Original => SU.Element (T.Original, Index),
         when Added    => SU.Element (T.Added, Index));

   function Bytes_Of (T : Table; P : Piece) return UTF_8_String
   is (Buffer_Slice (T, P.Source, P.Start, P.Start + P.Span - 1));

   --  Bytes of P preceding its Skip'th code point.  Code_Points = Span
   --  means the piece is pure ASCII, so the common case costs nothing.
   function Byte_Offset_In
     (T : Table; P : Piece; Skip : Natural) return Natural
   is
      Offset : Natural := 0;
   begin
      if P.Code_Points = P.Span then
         return Skip;
      end if;
      for Count in 1 .. Skip loop
         Offset :=
           @ + Sequence_Length (Byte_At (T, P.Source, P.Start + Offset));
      end loop;
      return Offset;
   end Byte_Offset_In;

   ---------------------------------------------------------------------------
   --  Locate: a code point position becomes a piece and an offset in it.
   ---------------------------------------------------------------------------

   procedure Locate
     (T        : Table;
      Position : Positive;
      Index    : out Positive;
      Offset   : out Natural)
   is
      Remaining : Natural := Position - 1;
   begin
      for I in T.Pieces.First_Index .. T.Pieces.Last_Index loop
         declare
            Count : constant Positive := T.Pieces.Element (I).Code_Points;
         begin
            if Remaining < Count then
               Index := I;
               Offset := Remaining;
               return;
            end if;
            Remaining := @ - Count;
         end;
      end loop;
      Index := T.Pieces.Last_Index + 1;
      Offset := 0;
   end Locate;

   ---------------------------------------------------------------------------
   --  Splice: the single operation that changes the table.  Replace Count
   --  pieces at First with With_Pieces, recording enough to undo it.  Insert
   --  and Delete are each exactly one call, which is what keeps every undo
   --  entry exactly reversible.
   ---------------------------------------------------------------------------

   procedure Splice
     (T           : in out Table;
      First       : Positive;
      Count       : Natural;
      With_Pieces : Piece_List)
   is
      Removed    : Piece_List;
      Byte_Delta : Integer := 0;
      CP_Delta   : Integer := 0;
      Line_Delta : Integer := 0;
   begin
      for I in First .. First + Count - 1 loop
         declare
            P : constant Piece := T.Pieces.Element (I);
         begin
            Removed.Append (P);
            Byte_Delta := @ - P.Span;
            CP_Delta := @ - P.Code_Points;
            Line_Delta := @ - P.Newlines;
         end;
      end loop;

      for P of With_Pieces loop
         Byte_Delta := @ + P.Span;
         CP_Delta := @ + P.Code_Points;
         Line_Delta := @ + P.Newlines;
      end loop;

      T.Undo_Log.Append
        (Edit_Record'
           (At_Index       => First,
            Removed        => Removed,
            Inserted       => Natural (With_Pieces.Length),
            Previous_Count => T.Total,
            Previous_Bytes => T.Total_Bytes,
            Previous_Lines => T.Total_Lines));

      if Count > 0 then
         T.Pieces.Delete (First, Ada.Containers.Count_Type (Count));
      end if;

      declare
         At_Index : Positive := First;
      begin
         for P of With_Pieces loop
            T.Pieces.Insert (At_Index, P);
            At_Index := @ + 1;
         end loop;
      end;

      T.Total := Natural (Integer (T.Total) + CP_Delta);
      T.Total_Bytes := Natural (Integer (T.Total_Bytes) + Byte_Delta);
      T.Total_Lines := Natural (Integer (T.Total_Lines) + Line_Delta);
   end Splice;

   ---------------------------------------------------------------------------
   --  Construction and measurement
   ---------------------------------------------------------------------------

   function Of_UTF_8 (Contents : UTF_8_String) return Table is
   begin
      return T : Table do
         T.Original := SU.To_Unbounded_String (Contents);
         T.Total_Bytes := Contents'Length;
         T.Total := Count_Code_Points (Contents);
         T.Total_Lines := Count_Newlines (Contents);
         if Contents'Length > 0 then
            T.Pieces.Append
              (Valid_Piece'
                 (Source      => Original,
                  Start       => 1,
                  Span        => Contents'Length,
                  Code_Points => T.Total,
                  Newlines    => T.Total_Lines));
         end if;
      end return;
   end Of_UTF_8;

   function Length (T : Table) return Natural
   is (T.Total);
   function Byte_Length (T : Table) return Natural
   is (T.Total_Bytes);
   function Line_Count (T : Table) return Positive
   is (T.Total_Lines + 1);
   function Piece_Count (T : Table) return Natural
   is (Natural (T.Pieces.Length));
   function Can_Undo (T : Table) return Boolean
   is (not T.Undo_Log.Is_Empty);

   function Element (T : Table; Position : Positive) return Wide_Wide_Character
   is
      Index  : Positive;
      Offset : Natural;
   begin
      Locate (T, Position, Index, Offset);
      declare
         P     : constant Piece := T.Pieces.Element (Index);
         First : constant Positive := P.Start + Byte_Offset_In (T, P, Offset);
         Size  : constant Natural :=
           Sequence_Length (Byte_At (T, P.Source, First));
      begin
         return
           WW.Decode (Buffer_Slice (T, P.Source, First, First + Size - 1)) (1);
      end;
   end Element;

   function To_UTF_8 (T : Table) return UTF_8_String is
      Result : UTF_8_String (1 .. T.Total_Bytes);
      Next   : Positive := 1;
   begin
      for P of T.Pieces loop
         Result (Next .. Next + P.Span - 1) := Bytes_Of (T, P);
         Next := @ + P.Span;
      end loop;
      return Result;
   end To_UTF_8;

   function To_Wide_Wide_String (T : Table) return Wide_Wide_String
   is (WW.Decode (To_UTF_8 (T)));

   --  Decode only the bytes the requested code points occupy, rather than
   --  decoding a whole piece to take a few characters out of it.
   function Slice
     (T : Table; From : Positive; To : Natural) return Wide_Wide_String
   is
      Result :
        Wide_Wide_String (1 .. (if To < From then 0 else To - From + 1));
      Next   : Positive := 1;
      Base   : Natural := 0;  --  code points before the current piece
   begin
      if To < From then
         return Result;
      end if;
      for P of T.Pieces loop
         if Base < To and then Base + P.Code_Points >= From then
            declare
               Low        : constant Positive := Integer'Max (1, From - Base);
               High       : constant Positive :=
                 Integer'Min (P.Code_Points, To - Base);
               First_Byte : constant Natural := Byte_Offset_In (T, P, Low - 1);
               Last_Byte  : constant Natural := Byte_Offset_In (T, P, High);
               Decoded    : constant Wide_Wide_String :=
                 WW.Decode
                   (Buffer_Slice
                      (T,
                       P.Source,
                       P.Start + First_Byte,
                       P.Start + Last_Byte - 1));
            begin
               Result (Next .. Next + Decoded'Length - 1) := Decoded;
               Next := @ + Decoded'Length;
            end;
         end if;
         Base := @ + P.Code_Points;
         exit when Base >= To;
      end loop;
      return Result;
   end Slice;

   ---------------------------------------------------------------------------
   --  Insert
   ---------------------------------------------------------------------------

   procedure Insert_UTF_8
     (T : in out Table; Before : Positive; Text : UTF_8_String)
   is
      New_Start : constant Positive := SU.Length (T.Added) + 1;
      Added_CPs : constant Natural := Count_Code_Points (Text);
      Added_LFs : constant Natural := Count_Newlines (Text);
      Index     : Positive;
      Offset    : Natural;
   begin
      if Text'Length = 0 then
         return;
      end if;

      Locate (T, Before, Index, Offset);

      if Offset = 0 then
         if Index > T.Pieces.First_Index
           and then
             (declare
                Prev : constant Piece := T.Pieces.Element (Index - 1);
              begin
                Prev.Source = Added
                and then Prev.Start + Prev.Span = New_Start)
         then
            --  Contiguous with the previous insertion: lengthen that piece
            --  instead of adding one, so typing forward costs no pieces.
            declare
               Prev : constant Piece := T.Pieces.Element (Index - 1);
            begin
               SU.Append (T.Added, Text);
               Splice
                 (T,
                  Index - 1,
                  1,
                  [Valid_Piece'
                     (Added,
                      Prev.Start,
                      Prev.Span + Text'Length,
                      Prev.Code_Points + Added_CPs,
                      Prev.Newlines + Added_LFs)]);
            end;
         else
            SU.Append (T.Added, Text);
            Splice
              (T,
               Index,
               0,
               [Valid_Piece'
                  (Added, New_Start, Text'Length, Added_CPs, Added_LFs)]);
         end if;

      else
         declare
            P          : constant Piece := T.Pieces.Element (Index);
            B          : constant Natural := Byte_Offset_In (T, P, Offset);
            --  0 < Offset < P.Code_Points, so 0 < B < P.Span and both
            --  halves below satisfy the Positive components.
            Left_Lines : constant Natural :=
              Count_Newlines
                (Buffer_Slice (T, P.Source, P.Start, P.Start + B - 1));
         begin
            SU.Append (T.Added, Text);
            Splice
              (T,
               Index,
               1,
               [Valid_Piece'(P.Source, P.Start, B, Offset, Left_Lines),
                Valid_Piece'
                  (Added, New_Start, Text'Length, Added_CPs, Added_LFs),
                Valid_Piece'
                  (P.Source,
                   P.Start + B,
                   P.Span - B,
                   P.Code_Points - Offset,
                   P.Newlines - Left_Lines)]);
         end;
      end if;
   end Insert_UTF_8;

   procedure Insert
     (T : in out Table; Before : Positive; Text : Wide_Wide_String) is
   begin
      --  Encode raises Encoding_Error on a surrogate or a value above
      --  U+10FFFF, both of which a Wide_Wide_Character can hold.
      Insert_UTF_8 (T, Before, WW.Encode (Text));
   end Insert;

   ---------------------------------------------------------------------------
   --  Delete
   ---------------------------------------------------------------------------

   procedure Delete (T : in out Table; From : Positive; Count : Natural) is
      Head_Index, Tail_Index   : Positive;
      Head_Offset, Tail_Offset : Natural;
      Rewrite                  : Piece_List;
   begin
      if Count = 0 then
         return;
      end if;

      Locate (T, From, Head_Index, Head_Offset);
      Locate (T, From + Count, Tail_Index, Tail_Offset);

      if Head_Offset > 0 then
         declare
            P : constant Piece := T.Pieces.Element (Head_Index);
            B : constant Natural := Byte_Offset_In (T, P, Head_Offset);
         begin
            Rewrite.Append
              (Valid_Piece'
                 (P.Source,
                  P.Start,
                  B,
                  Head_Offset,
                  Count_Newlines
                    (Buffer_Slice (T, P.Source, P.Start, P.Start + B - 1))));
         end;
      end if;

      if Tail_Offset > 0 then
         declare
            P : constant Piece := T.Pieces.Element (Tail_Index);
            B : constant Natural := Byte_Offset_In (T, P, Tail_Offset);
         begin
            Rewrite.Append
              (Valid_Piece'
                 (P.Source,
                  P.Start + B,
                  P.Span - B,
                  P.Code_Points - Tail_Offset,
                  Count_Newlines
                    (Buffer_Slice
                       (T, P.Source, P.Start + B, P.Start + P.Span - 1))));
         end;
      end if;

      Splice
        (T,
         Head_Index,
         (if Tail_Offset > 0
          then Tail_Index - Head_Index + 1
          else Tail_Index - Head_Index),
         Rewrite);
   end Delete;

   procedure Undo (T : in out Table) is
      Edit     : constant Edit_Record := T.Undo_Log.Last_Element;
      At_Index : Positive := Edit.At_Index;
   begin
      T.Undo_Log.Delete_Last;

      if Edit.Inserted > 0 then
         T.Pieces.Delete
           (Edit.At_Index, Ada.Containers.Count_Type (Edit.Inserted));
      end if;

      for P of Edit.Removed loop
         T.Pieces.Insert (At_Index, P);
         At_Index := @ + 1;
      end loop;

      T.Total := Edit.Previous_Count;
      T.Total_Bytes := Edit.Previous_Bytes;
      T.Total_Lines := Edit.Previous_Lines;
   end Undo;

   ---------------------------------------------------------------------------
   --  Lines
   --
   --  A piece whose Newlines is zero is skipped without its bytes ever
   --  being touched, which is the whole reason the count is cached.  The
   --  cost that remains is scanning the one or two pieces that do hold the
   --  surrounding breaks; a production editor replaces this with a line
   --  index, or with a tree carrying the same counts per node.
   ---------------------------------------------------------------------------

   procedure Line_Bounds
     (T : Table; Position : Positive; First : out Positive; Last : out Natural)
   is
      Index  : Positive;
      Offset : Natural;

      --  Both halves measure the distance from Position to the nearest line
      --  break and subtract, rather than recounting from the start of the
      --  buffer: the work is proportional to the length of the line, not to
      --  the offset into the file.  A piece with no break in it is skipped
      --  in constant time because its code point count is already known.

      function Line_Start return Positive is
         Behind : Natural := 0;
         K      : Integer := Index;
      begin
         while K >= T.Pieces.First_Index loop
            declare
               P    : constant Piece := T.Pieces.Element (K);
               Upto : constant Natural :=
                 (if K = Index then Offset else P.Code_Points);
            begin
               if P.Newlines = 0 then
                  Behind := @ + Upto;
               else
                  declare
                     B : Natural := Byte_Offset_In (T, P, Upto);
                  begin
                     while B > 0 loop
                        declare
                           Ch : constant Character :=
                             Byte_At (T, P.Source, P.Start + B - 1);
                        begin
                           if Ch = LF_Byte then
                              return Position - Behind;
                           elsif not Is_Continuation (Ch) then
                              Behind := @ + 1;
                           end if;
                        end;
                        B := @ - 1;
                     end loop;
                  end;
               end if;
            end;
            K := @ - 1;
         end loop;
         return Position - Behind;
      end Line_Start;

      function Line_End return Natural is
         Ahead : Natural := 0;
         K     : Integer := Index;
      begin
         while K <= T.Pieces.Last_Index loop
            declare
               P    : constant Piece := T.Pieces.Element (K);
               From : constant Natural := (if K = Index then Offset else 0);
            begin
               if P.Newlines = 0 then
                  Ahead := @ + (P.Code_Points - From);
               else
                  declare
                     B : Natural := Byte_Offset_In (T, P, From);
                  begin
                     while B < P.Span loop
                        declare
                           Ch : constant Character :=
                             Byte_At (T, P.Source, P.Start + B);
                        begin
                           if Ch = LF_Byte then
                              return Position + Ahead;
                           elsif not Is_Continuation (Ch) then
                              Ahead := @ + 1;
                           end if;
                        end;
                        B := @ + 1;
                     end loop;
                  end;
               end if;
            end;
            K := @ + 1;
         end loop;
         return T.Total;
      end Line_End;

   begin
      if T.Total = 0 then
         First := 1;      --  one empty line
         Last := 0;
      elsif Position > T.Total then
         --  One past the end: scan back from the very last byte.  If that
         --  byte is a break the scan stops at once and the line is empty;
         --  if it is not, this is the tail of the last line and the scan
         --  finds that line's start.
         Index := T.Pieces.Last_Index;
         Offset := T.Pieces.Last_Element.Code_Points;
         First := Line_Start;
         Last := T.Total;
      else
         Locate (T, Position, Index, Offset);
         First := Line_Start;
         Last := Line_End;
      end if;
   end Line_Bounds;

   ---------------------------------------------------------------------------
   --  Cursor movement.  The table's whole contribution is choosing the
   --  window; the rules live in Uax29.
   ---------------------------------------------------------------------------

   function Next_Cluster (T : Table; Position : Positive) return Positive is
      First : Positive;
      Last  : Natural;
   begin
      if Position > T.Total then
         return Position;
      end if;
      Line_Bounds (T, Position, First, Last);
      return
        Uax29.Next_Boundary (Slice (T, First, Last), Position - First + 1)
        + First
        - 1;
   end Next_Cluster;

   function Previous_Cluster (T : Table; Position : Positive) return Positive
   is
      First : Positive;
      Last  : Natural;
   begin
      if Position = 1 then
         return 1;
      end if;
      --  The line holding the code point we are stepping back over.  When
      --  Position starts a line, that is the previous line and Position
      --  lands one past its end, which Previous_Boundary accepts.
      Line_Bounds (T, Position - 1, First, Last);
      return
        Uax29.Previous_Boundary (Slice (T, First, Last), Position - First + 1)
        + First
        - 1;
   end Previous_Cluster;

   procedure Iterate_Lines
     (T : Table; From : Positive := 1; To : Positive := Positive'Last)
   is
      Number  : Positive := 1;
      Current : SU.Unbounded_String;
      Stopped : Boolean := False;
   begin
      Walk : for P of T.Pieces loop
         for Offset in 0 .. P.Span - 1 loop
            declare
               Ch : constant Character :=
                 Byte_At (T, P.Source, P.Start + Offset);
            begin
               SU.Append (Current, Ch);
               if Ch = LF_Byte then
                  if Number >= From then
                     Visit (Number, SU.To_String (Current));
                  end if;
                  if Number >= To then
                     Stopped := True;
                     exit Walk;
                  end if;
                  Number := @ + 1;
                  Current := SU.Null_Unbounded_String;
               end if;
            end;
         end loop;
      end loop Walk;

      --  The last line: whatever follows the final break, or the empty line
      --  that a buffer ending in one still has. Line_Count counts it.
      if not Stopped and then Number in From .. To then
         Visit (Number, SU.To_String (Current));
      end if;
   end Iterate_Lines;

   function Cluster_Count (T : Table) return Natural is
      Total : Natural := 0;
      procedure Count (Number : Positive; Line : UTF_8_String) is
         pragma Unreferenced (Number);
      begin
         Total := @ + Uax29.Cluster_Count (Decoded (Line));
      end Count;
      procedure Count_Lines is new Iterate_Lines (Count);
   begin
      Count_Lines (T);
      return Total;
   end Cluster_Count;

   ---------------------------------------------------------------------------
   --  Diagnostics
   ---------------------------------------------------------------------------

   function Stored_Bytes (T : Table) return Natural
   is (SU.Length (T.Original) + SU.Length (T.Added));

   function Image (N : Integer) return String
   is (Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both));

   function Describe (T : Table) return String is
      Result : SU.Unbounded_String;
   begin
      SU.Append
        (Result,
         Image (Piece_Count (T))
         & " piece(s), "
         & Image (T.Total)
         & " cp / "
         & Image (T.Total_Bytes)
         & " bytes / "
         & Image (Line_Count (T))
         & " line(s):");
      for P of T.Pieces loop
         SU.Append
           (Result,
            " "
            & (case P.Source is
                 when Original => "O",
                 when Added    => "A")
            & "[b"
            & Image (P.Start)
            & ".."
            & Image (P.Start + P.Span - 1)
            & " "
            & Image (P.Code_Points)
            & "cp"
            & (if P.Newlines > 0 then " " & Image (P.Newlines) & "nl" else "")
            & "]");
      end loop;
      return SU.To_String (Result);
   end Describe;

   ---------------------------------------------------------------------------
   --  The invariant.  Walking a piece's bytes by sequence length must land
   --  exactly on its end and account for exactly Code_Points characters --
   --  which fails the moment a piece begins or ends inside a UTF-8
   --  sequence -- and its cached counts must match a recount.
   ---------------------------------------------------------------------------

   function Consistent (T : Table; P : Piece) return Boolean is
      Bytes : constant UTF_8_String := Bytes_Of (T, P);
      I     : Integer := Bytes'First;
      Found : Natural := 0;
      Size  : Natural;
   begin
      while I <= Bytes'Last loop
         Size := Sequence_Length (Bytes (I));
         if Size = 0 or else I + Size - 1 > Bytes'Last then
            return False;
         end if;
         I := @ + Size;
         Found := @ + 1;
      end loop;
      return
        Found = P.Code_Points and then Count_Newlines (Bytes) = P.Newlines;
   end Consistent;

   function Buffer_Length (T : Table; Source : Buffer_Kind) return Natural
   is (case Source is
         when Original => SU.Length (T.Original),
         when Added    => SU.Length (T.Added));

   --  The invariant proper: O(pieces), so it stays affordable on a real
   --  file.  It still catches the failure mode that matters for Unicode,
   --  because a piece that begins or ends inside a UTF-8 sequence shows it
   --  at its own edges -- a first byte that is a continuation byte, or a
   --  following byte that is one.  Checking that costs two byte reads per
   --  piece rather than a walk of its whole span.
   function Well_Formed (T : Table) return Boolean is
      Bytes : Natural := 0;
      Count : Natural := 0;
      Lines : Natural := 0;
   begin
      for P of T.Pieces loop
         declare
            Limit : constant Natural := Buffer_Length (T, P.Source);
            Tail  : constant Natural := P.Start + P.Span;
         begin
            if Tail - 1 > Limit then
               return False;                     --  runs past its buffer
            elsif Is_Continuation (Byte_At (T, P.Source, P.Start)) then
               return False;                     --  begins mid-sequence
            elsif Tail <= Limit
              and then Is_Continuation (Byte_At (T, P.Source, Tail))
            then
               return False;                     --  ends mid-sequence
            end if;
         end;
         Bytes := @ + P.Span;
         Count := @ + P.Code_Points;
         Lines := @ + P.Newlines;
      end loop;
      return
        Bytes = T.Total_Bytes
        and then Count = T.Total
        and then Lines = T.Total_Lines;
   end Well_Formed;

   function Audit (T : Table) return Boolean is
   begin
      for P of T.Pieces loop
         if not Consistent (T, P) then
            return False;
         end if;
      end loop;
      return Well_Formed (T);
   end Audit;

end Utf8_Piece_Tables;
