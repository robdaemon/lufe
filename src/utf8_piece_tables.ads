--  Utf8_Piece_Tables -- Crowley's piece table ("Data Structures for Text
--  Sequences"), holding Unicode text.
--
--  Storage is UTF-8 bytes, so a file round-trips exactly and the original
--  buffer can be memory-mapped.  A position is a code point, so no edit can
--  cut a character in half.  Each piece caches how many code points and how
--  many line breaks its bytes hold, which is what keeps the table's own
--  bookkeeping proportional to the piece list rather than to the text.
--
--  Grapheme cluster boundaries are NOT a property of this data structure.
--  They are computed by Uax29 from tables generated out of the Unicode
--  Character Database, and the table only has to hand over a window of text.

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with Ada.Strings.UTF_Encoding;

package Utf8_Piece_Tables is

   subtype UTF_8_String is Ada.Strings.UTF_Encoding.UTF_8_String;

   function First_Invalid_Byte (Item : UTF_8_String) return Natural;
   --  0 when Item is well-formed UTF-8, otherwise the index of the byte
   --  where the first malformed sequence starts.  A loader needs the
   --  position, not just a yes or no: "this is not a text file" is far less
   --  useful than "byte 4,217 is not valid UTF-8".

   function Is_Valid_UTF_8 (Item : UTF_8_String) return Boolean
   is (First_Invalid_Byte (Item) = 0);
   --  Rejects truncated sequences, stray continuation bytes, overlong forms,
   --  encoded surrogates and anything above U+10FFFF.  Worth having because
   --  Wide_Wide_Character has 2**31 positions and so can hold values that
   --  are not Unicode scalar values at all.

   type Table is tagged limited private with Constant_Indexing => Element;

   function Of_UTF_8 (Contents : UTF_8_String) return Table
   with Pre => Is_Valid_UTF_8 (Contents);

   ---------------------------------------------------------------------------
   --  Four ways to measure the same text.  None is derivable from the
   --  others, and an editor needs all four: bytes to save the file, code
   --  points to edit without corrupting it, lines to navigate, clusters to
   --  move the cursor the way a user expects.
   ---------------------------------------------------------------------------

   function Length (T : Table) return Natural;
   function Byte_Length (T : Table) return Natural;
   function Line_Count (T : Table) return Positive;
   function Cluster_Count (T : Table) return Natural;

   function Element (T : Table; Position : Positive) return Wide_Wide_Character
   with Pre => Position <= Length (T);

   function Slice
     (T : Table; From : Positive; To : Natural) return Wide_Wide_String
   with
     Pre  => To <= Length (T) and then From <= To + 1,
     Post => Slice'Result'Length = (if To < From then 0 else To - From + 1);

   function To_UTF_8 (T : Table) return UTF_8_String
   with Post => To_UTF_8'Result'Length = Byte_Length (T);

   function To_Wide_Wide_String (T : Table) return Wide_Wide_String
   with Post => To_Wide_Wide_String'Result'Length = Length (T);

   ---------------------------------------------------------------------------
   --  Editing
   ---------------------------------------------------------------------------

   procedure Insert
     (T : in out Table; Before : Positive; Text : Wide_Wide_String)
   with
     Pre  => Before <= Length (T) + 1,
     Post => Length (T) = Length (T)'Old + Text'Length;

   procedure Insert_UTF_8
     (T : in out Table; Before : Positive; Text : UTF_8_String)
   with
     Pre  => Before <= Length (T) + 1 and then Is_Valid_UTF_8 (Text),
     Post => Byte_Length (T) = Byte_Length (T)'Old + Text'Length;

   procedure Delete (T : in out Table; From : Positive; Count : Natural)
   with
     Pre  => From + Count <= Length (T) + 1,
     Post => Length (T) = Length (T)'Old - Count;

   function Can_Undo (T : Table) return Boolean;
   procedure Undo (T : in out Table)
   with Pre => Can_Undo (T);

   ---------------------------------------------------------------------------
   --  Lines.  A line includes its terminator, so the line holding Position
   --  runs First .. Last and the next line starts at Last + 1.  A grapheme
   --  cluster can never span a line break, which is what makes a single
   --  line a safe window to segment on its own -- the property the cursor
   --  operations below rely on.
   ---------------------------------------------------------------------------

   procedure Line_Bounds
     (T : Table; Position : Positive; First : out Positive; Last : out Natural)
   with
     Pre  => Position <= Length (T) + 1,
     Post =>
       First <= Position
       and then Position <= Last + 1
       and then Last <= Length (T);
   --  Position = Length + 1 is accepted, because a buffer whose last byte
   --  is a line break has one more line than it has breaks: an empty one
   --  the cursor can still sit on. Line_Count counts it, so the two agree.
   --  There, and for an empty buffer, Last is First - 1.

   generic
      with procedure Visit (Number : Positive; Line : UTF_8_String);
   procedure Iterate_Lines
     (T : Table; From : Positive := 1; To : Positive := Positive'Last);
   --  Walks the buffer once, handing each line in From .. To to Visit with
   --  its own bytes, terminator included.
   --
   --  Line_Bounds is the wrong primitive for a pass over many lines. It
   --  turns a code point position into a byte offset by walking the
   --  enclosing piece from its start, which costs nothing for an all-ASCII
   --  piece and O(prefix) for any other -- so calling it per line is
   --  quadratic. On a 1.4 MB file with one accented character per line that
   --  is about 35 billion steps. Here the byte position is carried forward
   --  instead and a whole pass is linear.

   ---------------------------------------------------------------------------
   --  Cursor movement, by grapheme cluster rather than by code point.
   --  Delegated to Uax29; this package contributes only the window.
   ---------------------------------------------------------------------------

   function Next_Cluster (T : Table; Position : Positive) return Positive
   with
     Pre  => Position <= Length (T) + 1,
     Post => Next_Cluster'Result > Position or else Position > Length (T);

   function Previous_Cluster (T : Table; Position : Positive) return Positive
   with
     Pre  => Position <= Length (T) + 1,
     Post => Previous_Cluster'Result <= Position;

   function Audit (T : Table) return Boolean;
   --  The exhaustive structural check: walks every byte of every piece and
   --  recounts its code points and line breaks.  The Type_Invariant does
   --  deliberately less than this, because an O(text) check on every call
   --  makes a -gnata build unusable on a real file -- a 1.4 MB buffer takes
   --  tens of gigabytes of rescanning to segment.  Tests call this instead.

   function Piece_Count (T : Table) return Natural;

   function Stored_Bytes (T : Table) return Natural;
   --  Bytes held in the two buffers, including text that no piece describes
   --  any more.  This never decreases: deleting text drops a descriptor, it
   --  does not reclaim storage.  Compare with Byte_Length to see how much of
   --  what is held is still live.

   function Describe (T : Table) return String;

private

   package SU renames Ada.Strings.Unbounded;

   type Buffer_Kind is (Original, Added);

   type Piece is record
      Source      : Buffer_Kind;
      Start       : Positive;  --  first byte within Source
      Span        : Positive;  --  length in bytes
      Code_Points : Positive;  --  code points those bytes encode
      Newlines    : Natural;   --  U+000A among them
   end record;

   subtype Valid_Piece is Piece
   with
     Dynamic_Predicate =>
       Valid_Piece.Code_Points <= Valid_Piece.Span
       and then Valid_Piece.Newlines <= Valid_Piece.Code_Points;
   --  UTF-8 spends at least one byte per code point, and a line break is one
   --  code point, so both hold for every piece ever built.  Stated as a
   --  subtype so the aggregates in the body are checked while the vector
   --  below still stores the plain record.

   package Piece_Vectors is new
     Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Piece);

   subtype Piece_List is Piece_Vectors.Vector;

   type Edit_Record is record
      At_Index       : Positive;
      Removed        : Piece_List;
      Inserted       : Natural;
      Previous_Count : Natural;
      Previous_Bytes : Natural;
      Previous_Lines : Natural;
   end record;

   package Edit_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Edit_Record);

   function Well_Formed (T : Table) return Boolean;

   type Table is tagged limited record
      Original    : SU.Unbounded_String;  --  UTF-8, written once
      Added       : SU.Unbounded_String;  --  UTF-8, append only
      Pieces      : Piece_List;
      Total       : Natural := 0;  --  code points
      Total_Bytes : Natural := 0;
      Total_Lines : Natural := 0;  --  line breaks, so lines = this + 1
      Undo_Log    : Edit_Vectors.Vector;
   end record
   with Type_Invariant => Well_Formed (Table);

end Utf8_Piece_Tables;
