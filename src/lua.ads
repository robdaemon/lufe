with Interfaces.C; use Interfaces.C;
with System;

package Lua is
   type Lua_Status is (Ok, Yield, Err_Run, Err_Syntax, Err_Mem, Err_Err);

   type Lua_Type is
     (Type_None,
      Type_Nil,
      Type_Boolean,
      Type_Light_User_Data,
      Type_Number,
      Type_String,
      Type_Table,
      Type_Function,
      Type_User_Data,
      Type_Thread);

   Min_Stack   : constant := 20;
   Lua_Id_Size : constant := 60;

   type Lua_Registry_Index is (Idx_Main_Thread, Idx_Globals);

   type Lua_State is new System.Address;

   type Lua_User_Data is new System.Address;
   type Lua_Light_User_Data is new System.Address;

   type Const_Char_Ptr is access constant char with Convention => C;

   subtype Lua_Number is double;
   subtype Lua_Integer is ptrdiff_t;
   subtype Lua_Unsigned is unsigned;
   subtype Lua_K_Context is ptrdiff_t;

   type Lua_C_Function is access function (State : Lua_State) return Integer;
   type Lua_K_Function is
     access function (State : Lua_State; Ctx : Lua_K_Context) return Integer;

   type Lua_Reader_Function is
     access function
       (State : Lua_State; Ud : System.Address; Sz : not null access size_t)
        return Const_Char_Ptr;

   type Lua_Writer_Function is
     access function
       (State : Lua_State;
        P     : System.Address;
        Sz    : size_t;
        Ud    : System.Address) return Integer;

   type Lua_Allocator_Function is
     access function
       (Ud    : System.Address;
        Ptr   : System.Address;
        OSize : size_t;
        NSize : size_t) return System.Address;

   type Lua_Warn_Procedure is
     access procedure
       (Ud : System.Address; Msg : Const_Char_Ptr; ToCont : Integer);

   type Lua_Debug is record
      Event          : Integer;
      Name           : Const_Char_Ptr;
      Name_What      : Const_Char_Ptr;
      What           : Const_Char_Ptr;
      Source         : Const_Char_Ptr;
      Src_Len        : size_t;
      Current_Line   : Integer;
      Line_Defined   : Integer;
      Num_Upvalues   : unsigned_char;
      Num_Parameters : unsigned_char;
      Is_Var_Arg     : char;
      Extra_Args     : unsigned_char;
      Is_Tail_Call   : char;
      F_Transfer     : Integer;
      N_Transfer     : Integer;
      Short_Src      : Interfaces.C.char_array (0 .. Lua_Id_Size - 1);
      --  private part
      I_CI           : int;
   end record;

   type Lua_Hook_Procedure is
     access procedure (State : Lua_State; Debug : access Lua_Debug);

   Lua_Type_Error     : exception;
   Lua_Override_Error : exception;
   Lua_Error          : exception;

   --
   --  State functions
   --
   function New_State return Lua_State;
   procedure Close (State : Lua_State);

   --
   --  Library functions
   --
   procedure Open_Selected_Libraries
     (State : Lua_State; Load : Integer; Preload : Integer);
   procedure Open_Libraries (State : Lua_State);

private

   pragma Convention (C, Lua_Status);
   for Lua_Type use
     (Type_None            => -1,
      Type_Nil             => 0,
      Type_Boolean         => 1,
      Type_Light_User_Data => 2,
      Type_Number          => 3,
      Type_String          => 4,
      Type_Table           => 5,
      Type_Function        => 6,
      Type_User_Data       => 7,
      Type_Thread          => 8);
   pragma Convention (C, Lua_Type);
   pragma Convention (C, Lua_C_Function);
   pragma Convention (C, Lua_K_Function);

   pragma Import (C, New_State, "luaL_newstate");
   pragma Import (C, Close, "lua_close");
   pragma Import (C, Open_Selected_Libraries, "luaL_openselectedlibs");

end Lua;
