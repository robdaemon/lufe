with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;

package body Text_Files is

   package SIO renames Ada.Streams.Stream_IO;

   CR : constant Character := Character'Val (13);
   LF : constant Character := Character'Val (10);

   type Bytes_Access is access String;
   procedure Free is new Ada.Unchecked_Deallocation (String, Bytes_Access);

   --  Read the whole file into one String.  String'Read moves one byte per
   --  Character, so nothing is translated on the way in -- which is the
   --  reason this uses Stream_IO rather than Text_IO, whose whole purpose
   --  is the line-ending handling we do not want.
   function Read_Whole (Path : String) return Bytes_Access is
      File   : SIO.File_Type;
      Result : Bytes_Access;
   begin
      SIO.Open (File, SIO.In_File, Path);
      Result := new String (1 .. Natural (SIO.Size (File)));
      if Result'Length > 0 then
         String'Read (SIO.Stream (File), Result.all);
      end if;
      SIO.Close (File);
      return Result;
   exception
      when others =>
         Free (Result);
         if SIO.Is_Open (File) then
            SIO.Close (File);
         end if;
         raise;
   end Read_Whole;

   function Load (Path : String) return Table is
      Raw : Bytes_Access := Read_Whole (Path);
      Bad : constant Natural := Utf8_Piece_Tables.First_Invalid_Byte (Raw.all);
   begin
      if Bad /= 0 then
         Free (Raw);
         Ada.Exceptions.Raise_Exception
           (Encoding_Error'Identity,
            "byte" & Bad'Image & " starts a sequence that is not valid UTF-8");
      end if;

      --  The table copies the bytes into its own original buffer, so the
      --  scratch copy can go as soon as it is built.
      return T : Table := Utf8_Piece_Tables.Of_UTF_8 (Raw.all) do
         Free (Raw);
      end return;
   exception
      when Encoding_Error =>
         raise;
      when others =>
         Free (Raw);
         raise;
   end Load;

   procedure Save (T : Table; Path : String) is
      File : SIO.File_Type;
   begin
      SIO.Create (File, SIO.Out_File, Path);
      String'Write (SIO.Stream (File), Utf8_Piece_Tables.To_UTF_8 (T));
      SIO.Close (File);
   exception
      when others =>
         if SIO.Is_Open (File) then
            SIO.Close (File);
         end if;
         raise;
   end Save;

   function Matches_File (T : Table; Path : String) return Boolean is
      Raw  : Bytes_Access := Read_Whole (Path);
      Same : constant Boolean := Raw.all = Utf8_Piece_Tables.To_UTF_8 (T);
   begin
      Free (Raw);
      return Same;
   end Matches_File;

   function Inspect (T : Table) return Facts is
      Content : constant String := Utf8_Piece_Tables.To_UTF_8 (T);
      Result  : Facts;
   begin
      Result.Has_BOM :=
        Content'Length >= 3
        and then Content (Content'First) = Character'Val (16#EF#)
        and then Content (Content'First + 1) = Character'Val (16#BB#)
        and then Content (Content'First + 2) = Character'Val (16#BF#);

      for I in Content'Range loop
         if Content (I) = LF then
            if I > Content'First and then Content (I - 1) = CR then
               Result.CRLF_Count := @ + 1;
            else
               Result.Bare_LF_Count := @ + 1;
            end if;
         end if;
      end loop;

      Result.Final_Newline :=
        Content'Length > 0 and then Content (Content'Last) = LF;

      Result.Endings :=
        (if Result.CRLF_Count + Result.Bare_LF_Count = 0
         then None
         elsif Result.Bare_LF_Count = 0
         then CRLF_Only
         elsif Result.CRLF_Count = 0
         then LF_Only
         else Mixed);

      return Result;
   end Inspect;

end Text_Files;
