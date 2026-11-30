package body Lua is

   procedure Open_Libraries (State : Lua_State) is
   begin
      Open_Selected_Libraries (State => State, Load => -1, Preload => 0);
   end Open_Libraries;

end Lua;
