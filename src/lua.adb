with Interfaces.C.Strings; use Interfaces.C.Strings;

package body Lua is

   procedure Open_Libraries (State : Lua_State) is
   begin
      Open_Selected_Libraries (State => State, Load => -1, Preload => 0);
   end Open_Libraries;

   procedure Load_String (State : Lua_State; Str : String) is
      function Load_String_C
        (State : Lua_State; Str : chars_ptr) return Lua_Status;
      pragma Import (C, Load_String_C, "luaL_loadstring");

      Str_Ptr : chars_ptr := New_String (Str);
      Result  : constant Lua_Status := Load_String_C (State, Str_Ptr);
   begin
      Free (Str_Ptr);

      if Result /= Ok then
         declare
            Error_Message : constant String := To_Ada (State, -1);
         begin
            Pop (State);
            raise Lua_Error with Result'Img & ": " & Error_Message;
         end;
      end if;
   end Load_String;

   procedure Push (State : Lua_State) is
      procedure Push_Nil (State : Lua_State);
      pragma Import (C, Push_Nil, "lua_pushnil");
   begin
      Push_Nil (State);
   end Push;

   procedure Push (State : Lua_State; Data : Lua_Unsigned) is
      Signed_Data : constant Lua_Integer := Lua_Integer (Data);
   begin
      Push (State, Signed_Data);
   end Push;

   procedure Push (State : Lua_State; Data : Lua_Number) is
      procedure Push_Number (State : Lua_State; Data : Lua_Number);
      pragma Import (C, Push_Number, "lua_pushnumber");
   begin
      Push_Number (State, Data);
   end Push;

   procedure Push (State : Lua_State; Data : Lua_Integer) is
      procedure Push_Integer (State : Lua_State; Data : Lua_Integer);
      pragma Import (C, Push_Integer, "lua_pushinteger");
   begin
      Push_Integer (State, Data);
   end Push;

   procedure Push (State : Lua_State; Data : String) is
      function Push_L_String
        (State : Lua_State; Str_Addr : System.Address; Str_Size : size_t)
         return chars_ptr;
      pragma Import (C, Push_L_String, "lua_pushlstring");

      Result : chars_ptr;
      pragma Unreferenced (Result);
   begin
      Result := Push_L_String (State, Data'Address, Data'Length);
   end Push;

   procedure Push (State : Lua_State; Data : Boolean) is
      procedure Push_Boolean (State : Lua_State; Data : Integer);
      pragma Import (C, Push_Boolean, "lua_pushboolean");
   begin
      if Data then
         Push_Boolean (State, 1);
      else
         Push_Boolean (State, 0);
      end if;
   end Push;

   procedure Push (State : Lua_State; Data : Lua_Light_User_Data) is
      procedure Push_Light_User_Data
        (State : Lua_State; Data : Lua_Light_User_Data);
      pragma Import (C, Push_Light_User_Data, "lua_pushlightuserdata");
   begin
      Push_Light_User_Data (State, Data);
   end Push;

   procedure Pop (State : Lua_State; Num : Integer := -1) is
   begin
      Set_Top (State, -Num - 1);
   end Pop;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Integer is
      function To_Integer_X
        (State : Lua_State; Index : Lua_Index; Success : in out Integer)
         return Lua_Integer;
      pragma Import (C, To_Integer_X, "lua_tointegerx");

      Success : Integer := 0;
      Result  : constant Lua_Integer := To_Integer_X (State, Index, Success);
   begin
      if Success = 0 then
         raise Lua_Type_Error with "an integer was expected";
      end if;

      return Result;
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Number is
      function To_Number_X
        (State : Lua_State; Index : Lua_Index; Success : in out Integer)
         return Lua_Number;
      pragma Import (C, To_Number_X, "lua_tonumberx");

      Success : Integer := 0;
      Result  : constant Lua_Number := To_Number_X (State, Index, Success);
   begin
      if Success = 0 then
         raise Lua_Type_Error with "a number (float) was expected";
      end if;

      return Result;
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Unsigned
   is
      Result_Signed : constant Lua_Integer := To_Ada (State, Index);
      Result        : Lua_Unsigned;
   begin
      Result := Lua.Lua_Unsigned (Result_Signed);
      return Result;
   exception
      when Constraint_Error =>
         raise Lua_Type_Error with "an unsigned integer was expected";
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Boolean is
      function To_Boolean
        (State : Lua_State; Index : Lua_Index) return Integer;
      pragma Import (C, To_Boolean, "lua_toboolean");
   begin
      if To_Boolean (State, Index) = 0 then
         return False;
      else
         return True;
      end if;
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return String is
      function To_L_String
        (State : Lua_State; Index : Lua_Index; Length : out size_t)
         return chars_ptr;
      pragma Import (C, To_L_String, "lua_tolstring");

      Length : size_t;
   begin
      return Value (To_L_String (State, Index, Length));
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_C_Function
   is
      function To_C_Function
        (State : Lua_State; Index : Lua_Index) return Lua_C_Function;
      pragma Import (C, To_C_Function, "lua_tocfunction");
   begin
      return To_C_Function (State, Index);
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_User_Data
   is
      function To_User_Data
        (State : Lua_State; Index : Lua_Index) return Lua_User_Data;
      pragma Import (C, To_User_Data, "lua_touserdata");
   begin
      return To_User_Data (State, Index);
   end To_Ada;

   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_State is
      function To_Thread
        (State : Lua_State; Index : Lua_Index) return Lua_State;
      pragma Import (C, To_Thread, "lua_tothread");
   begin
      return To_Thread (State, Index);
   end To_Ada;

   procedure PCall
     (State                 : Lua_State;
      Num_Args              : Integer := 0;
      Num_Results           : Integer := 0;
      Err_Function          : Integer := 0;
      Context               : Integer := 0;
      Continuation_Function : Lua_C_Function := null)
   is

      Result : constant Lua_Status :=
        PCall
          (State,
           Num_Args,
           Num_Results,
           Err_Function,
           Context,
           Continuation_Function);
   begin
      if Result /= Ok then
         declare
            Error_Message : constant String := To_Ada (State, -1);
         begin
            Pop (State);
            raise Lua_Error with Result'Img & ": " & Error_Message;
         end;
      end if;
   end PCall;
end Lua;
