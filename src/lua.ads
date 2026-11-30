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
   Null_State : constant Lua_State := Lua_State (System.Null_Address);

   type Lua_User_Data is new System.Address;
   type Lua_Light_User_Data is new System.Address;

   type Const_Char_Ptr is access constant char with Convention => C;

   subtype Lua_Number is double;
   subtype Lua_Integer is ptrdiff_t;
   subtype Lua_Unsigned is unsigned;
   subtype Lua_K_Context is ptrdiff_t;
   subtype Lua_Index is Integer;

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

   --
   --  Load functions
   --
   procedure Load_String (State : Lua_State; Str : String);

   --
   --  Lua stack functions
   --
   procedure Set_Top (State : Lua_State; Index : Lua_Index);
   --  Set the stack top to this index
   --  @param State the Lua state
   --  @param Index the new index

   procedure Push (State : Lua_State);
   --  Push a nil onto the stack
   --  @param State the Lua state

   procedure Push (State : Lua_State; Data : Lua_Unsigned);
   --  Push a Lua unsigned number onto the stack
   --  @param State the Lua state
   --  @param Data the unsigned number

   procedure Push (State : Lua_State; Data : Lua_Number);
   --  Push a Lua number onto the stack
   --  @param State the Lua state
   --  @param Data the number

   procedure Push (State : Lua_State; Data : Lua_Integer);
   --  Push an Integer onto the stack
   --  @param State the Lua state
   --  @param Data the number

   procedure Push (State : Lua_State; Data : String);
   --  Push a String onto the stack
   --  @param State the Lua state
   --  @param Data the String

   procedure Push (State : Lua_State; Data : Boolean);
   --  Push a Boolean onto the stack
   --  @param State the Lua state
   --  @param Data the Boolean

   procedure Push (State : Lua_State; Data : Lua_Light_User_Data);
   --  Push a light userdata onto the stack. Userdata is how you
   --  represent C values in Lua - it represents a pointer (System.Address)
   --  @param State the Lua state
   --  @param Data the userdata (System.Address)

   procedure Pop (State : Lua_State; Num : Integer := -1);
   --  Pop Num values from the Lua stack
   --  @param State the Lua state
   --  @param Num the number of items to pop

   --
   --  Conversion functions
   --  These help with exchanging data with Ada
   --
   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Integer;
   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Number;
   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_Unsigned;
   function To_Ada (State : Lua_State; Index : Lua_Index) return Boolean;
   function To_Ada (State : Lua_State; Index : Lua_Index) return String;
   function To_Ada
     (State : Lua_State; Index : Lua_Index) return Lua_C_Function;
   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_User_Data;
   function To_Ada (State : Lua_State; Index : Lua_Index) return Lua_State;

   --
   --  Procedure calls
   --

   function PCall
     (State                 : Lua_State;
      Num_Args              : Integer := 0;
      Num_Results           : Integer := 0;
      Err_Function          : Integer := 0;
      Context               : Integer := 0;
      Continuation_Function : Lua_C_Function := null) return Lua_Status;
   pragma Import (C, PCall, "lua_pcallk");

   procedure PCall
     (State                 : Lua_State;
      Num_Args              : Integer := 0;
      Num_Results           : Integer := 0;
      Err_Function          : Integer := 0;
      Context               : Integer := 0;
      Continuation_Function : Lua_C_Function := null);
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

   pragma Import (C, Set_Top, "lua_settop");
end Lua;
