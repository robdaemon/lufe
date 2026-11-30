with Ada.Command_Line; use Ada.Command_Line;
with Ada.Exceptions;
with Ada.IO_Exceptions;
with Ada.Real_Time;    use Ada.Real_Time;
with Ada.Strings.Fixed;
with Ada.Strings.UTF_Encoding.Wide_Wide_Strings;
with Ada.Text_IO;      use Ada.Text_IO;

with Lua;
with System;
with Text_Files;
with Utf8_Piece_Tables; use Utf8_Piece_Tables;

procedure Lufe is
   use type Lua.Lua_State;
   use type System.Address;

   State : Lua.Lua_State;

   package WW renames Ada.Strings.UTF_Encoding.Wide_Wide_Strings;

   Newline : constant Wide_Wide_Character := Wide_Wide_Character'Val (10);

   function Grouped (N : Natural) return String is
      Plain  : constant String :=
        Ada.Strings.Fixed.Trim (N'Image, Ada.Strings.Both);
      Result : String (1 .. Plain'Length + (Plain'Length - 1) / 3);
      Target : Natural := Result'Last;
      Run    : Natural := 0;
   begin
      for I in reverse Plain'Range loop
         if Run = 3 then
            Result (Target) := ',';
            Target := @ - 1;
            Run := 0;
         end if;
         Result (Target) := Plain (I);
         Target := @ - 1;
         Run := @ + 1;
      end loop;
      return Result;
   end Grouped;

   function Milliseconds (D : Duration) return String
   is (Ada.Strings.Fixed.Trim
         (Natural'Image (Natural (D * 1000.0)), Ada.Strings.Both)
       & " ms");

   --  "12" or "12-40"; a bare number means that line alone.
   function Parse_Range (Text : String; From, To : out Positive) return Boolean
   is
      Dash : constant Natural := Ada.Strings.Fixed.Index (Text, "-");
   begin
      if Dash = 0 then
         From := Positive'Value (Text);
         To := From;
      else
         From := Positive'Value (Text (Text'First .. Dash - 1));
         To := Positive'Value (Text (Dash + 1 .. Text'Last));
      end if;
      return To >= From;
   exception
      when others =>
         return False;
   end Parse_Range;

   procedure Print_Lines (T : Table; From, To : Positive) is
      procedure Show (Number : Positive; Line : UTF_8_String) is
      begin
         Put (Ada.Strings.Fixed.Tail (Number'Image, 6) & "  ");
         --  The line carries its own terminator, so only a last line
         --  without one, and the empty final line, need a break added.
         Put (Line);
         if Line'Length = 0 or else Line (Line'Last) /= Character'Val (10) then
            New_Line;
         end if;
      end Show;
      procedure Show_Lines is new Iterate_Lines (Show);
   begin
      Show_Lines (T, From, To);
   end Print_Lines;

   procedure Report (Path : String; T : Table; Load_Time : Duration) is
      Info : constant Text_Files.Facts := Text_Files.Inspect (T);
      use type Text_Files.Line_Ending;
   begin
      Put_Line (Path);
      Put_Line
        ("  "
         & Grouped (Byte_Length (T))
         & " bytes, "
         & Grouped (Length (T))
         & " code points, "
         & Grouped (Cluster_Count (T))
         & " clusters, "
         & Grouped (Line_Count (T))
         & " lines");
      Put_Line
        ("  encoding: UTF-8"
         & (if Info.Has_BOM then " with a BOM" else ", no BOM")
         & ", "
         & (case Info.Endings is
              when Text_Files.None      => "no line breaks",
              when Text_Files.LF_Only   => "LF endings",
              when Text_Files.CRLF_Only => "CRLF endings",
              when Text_Files.Mixed     =>
                Grouped (Info.CRLF_Count)
                & " CRLF and "
                & Grouped (Info.Bare_LF_Count)
                & " bare LF, mixed")
         & (if Info.Final_Newline
            then ", final newline"
            else ", no final newline"));
      Put_Line
        ("  loaded in "
         & Milliseconds (Load_Time)
         & " as "
         & Grouped (Piece_Count (T))
         & " piece"
         & (if Piece_Count (T) = 1 then "" else "s")
         & ", round trip "
         & (if Text_Files.Matches_File (T, Path)
            then "byte-exact"
            else "DIFFERS"));
   end Report;

   Hello_World : constant String := "print('hello world from Lua')";
begin
   State := Lua.New_State;
   if State = Lua.Null_State then
      Put_Line (Standard_Error, "Unable to initialize the Lua interpreter");
      Set_Exit_Status (Failure);
      return;
   end if;

   Put ("Lua state = ");
   Put_Line (State'Image);

   Lua.Open_Libraries (State);

   Lua.Load_String (State, Hello_World);

   Lua.PCall (State);

   if Argument_Count = 0 then
      Put_Line
        (Standard_Error,
         "usage: pt <file> [line | first-last | --save <out>]");
      Set_Exit_Status (Failure);
      return;
   end if;

   declare
      Path     : constant String := Argument (1);
      Started  : constant Time := Clock;
      T        : Table := Text_Files.Load (Path);
      Elapsed  : constant Duration := To_Duration (Clock - Started);
      From, To : Positive;
   begin
      Report (Path, T, Elapsed);

      if Argument_Count >= 2 and then Argument (2) = "--save" then
         if Argument_Count < 3 then
            Put_Line (Standard_Error, "--save needs a path to write to");
            Set_Exit_Status (Failure);
         else
            Text_Files.Save (T, Argument (3));
            Put_Line
              ("  wrote "
               & Grouped (Byte_Length (T))
               & " bytes to "
               & Argument (3)
               & ", "
               & (if Text_Files.Matches_File (T, Argument (3))
                  then "byte-exact"
                  else "DIFFERS"));
         end if;
      elsif Argument_Count >= 2 then
         if Parse_Range (Argument (2), From, To) then
            New_Line;
            Print_Lines (T, From, To);
         else
            Put_Line
              (Standard_Error, "not a line range: """ & Argument (2) & """");
            Set_Exit_Status (Failure);
         end if;
      end if;
   end;

   Lua.Close (State);

exception
   when E : Text_Files.Encoding_Error =>
      Put_Line
        (Standard_Error,
         Argument (1) & ": " & Ada.Exceptions.Exception_Message (E));
      Set_Exit_Status (Failure);
   when Ada.IO_Exceptions.Name_Error =>
      Put_Line (Standard_Error, Argument (1) & ": no such file");
      Set_Exit_Status (Failure);
   when Ada.IO_Exceptions.Use_Error =>
      Put_Line (Standard_Error, Argument (1) & ": cannot be read");
      Set_Exit_Status (Failure);
end Lufe;
