--  Text_Files -- getting a file into and out of a piece table.
--
--  The contract is byte exactness in both directions: what is read is what
--  was on disk, and what is written is what the buffer holds.  No
--  line-ending translation, no decode-and-re-encode pass, no silent repair
--  of malformed input.  An editor that quietly rewrites bytes it did not
--  mean to touch is worse than one that refuses to open the file.

with Utf8_Piece_Tables;

package Text_Files is

   subtype Table is Utf8_Piece_Tables.Table;

   Encoding_Error : exception;
   --  The file's bytes are not well-formed UTF-8.  The exception message
   --  names the offending byte, because "this is not a text file" is much
   --  less useful to someone than "byte 4,217 is not valid UTF-8".

   function Load (Path : String) return Table;
   --  Reads Path byte for byte and loads it as the table's original buffer.
   --  Propagates Ada.IO_Exceptions.Name_Error when the file is not there,
   --  and raises Encoding_Error when its bytes are not UTF-8.

   procedure Save (T : Table; Path : String);
   --  Writes the buffer's bytes exactly, creating or replacing Path.

   function Matches_File (T : Table; Path : String) return Boolean;
   --  True when the buffer's bytes are identical to what is on disk.  Worth
   --  having as a check at load time, and as the test that a save is a
   --  no-op when nothing was edited.

   type Line_Ending is (None, LF_Only, CRLF_Only, Mixed);

   type Facts is record
      Has_BOM       : Boolean := False;
      Endings       : Line_Ending := None;
      CRLF_Count    : Natural := 0;
      Bare_LF_Count : Natural := 0;
      Final_Newline : Boolean := False;
   end record;

   function Inspect (T : Table) return Facts;
   --  What a save has to preserve.  Derived from the buffer rather than
   --  captured when the file was read, so it stays true after editing.

end Text_Files;
