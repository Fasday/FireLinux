{ Independent GTK 3 drag source and destination for the X11 backend. }
unit Host.Gtk;

interface

procedure RunGtkPeer(const Direction, Payload: string);

implementation

uses System.SysUtils, Host.Process, Host.Payloads;

type
  TTarget = record
    Name: PAnsiChar;
    Flags, Info: Cardinal;
  end;

var
  Init: function(Argc, Argv: Pointer): Integer; cdecl;
  WindowNew: function(Kind: Integer): Pointer; cdecl;
  EventBoxNew: function: Pointer; cdecl;
  SetTitle: procedure(Widget: Pointer; Text: PAnsiChar); cdecl;
  Decorate: procedure(Widget: Pointer; Value: Integer); cdecl;
  SetSize, MoveWindow: procedure(Widget: Pointer; X, Y: Integer); cdecl;
  Add: procedure(Parent, Widget: Pointer); cdecl;
  ShowAll: procedure(Widget: Pointer); cdecl;
  SetSource, SetDest: procedure(Widget: Pointer; Flags: Cardinal; Target: Pointer; Count, Actions: Integer); cdecl;
  Connect: function(Widget: Pointer; Name: PAnsiChar; Handler, Data, Release: Pointer; Flags: Integer): NativeUInt; cdecl;
  SetData: procedure(Selection, Target: Pointer; Bits: Integer; Data: PAnsiChar; Size: Integer); cdecl;
  GetTarget, GetData: function(Selection: Pointer): Pointer; cdecl;
  GetLength: function(Selection: Pointer): Integer; cdecl;
  Finish: procedure(Context: Pointer; Success, Delete: Integer; Time: Cardinal); cdecl;
  Timeout: function(Interval: Cardinal; Callback, Data: Pointer): Cardinal; cdecl;
  Main, Quit: procedure; cdecl;
  Success: Boolean;
  Bytes: UTF8String;

function EndLoop(Data: Pointer): Integer; cdecl;
begin
  Quit();
  Result := 0;
end;

procedure Sent(Widget, Context, Selection: Pointer; Info, Time: Cardinal; Data: Pointer); cdecl;
begin
  SetData(Selection, GetTarget(Selection), 8, PAnsiChar(Bytes), Length(Bytes));
  Success := True;
end;

procedure DragEnd(Widget, Context, Data: Pointer); cdecl;
begin
  Quit();
end;

procedure Received(Widget, Context: Pointer; X, Y: Integer; Selection: Pointer; Info, Time: Cardinal; Data: Pointer); cdecl;
begin
  var Count := GetLength(Selection);
  Success := (Count = Length(Bytes)) and CompareMem(GetData(Selection), PAnsiChar(Bytes), Count);
  Writeln('received ', Count, ' bytes');
  Finish(Context, Ord(Success), 0, Time);
  Timeout(200, @EndLoop, nil);
end;

procedure RunGtkPeer(const Direction, Payload: string);
const
  CopyAction = 2;
  Button1Mask = 1 shl 8;
  AllDefaults = 7;
begin
  Require(GetEnvironmentVariable('GDK_BACKEND') = 'x11', 'Requires private X11');
  var Lib := TLibrary.Open('libgtk-3.so.0');
  Init := Lib.Symbol('gtk_init_check');
  WindowNew := Lib.Symbol('gtk_window_new');
  EventBoxNew := Lib.Symbol('gtk_event_box_new');
  SetTitle := Lib.Symbol('gtk_window_set_title');
  Decorate := Lib.Symbol('gtk_window_set_decorated');
  SetSize := Lib.Symbol('gtk_window_set_default_size');
  MoveWindow := Lib.Symbol('gtk_window_move');
  Add := Lib.Symbol('gtk_container_add');
  ShowAll := Lib.Symbol('gtk_widget_show_all');
  SetSource := Lib.Symbol('gtk_drag_source_set');
  SetDest := Lib.Symbol('gtk_drag_dest_set');
  Connect := Lib.Symbol('g_signal_connect_data');
  SetData := Lib.Symbol('gtk_selection_data_set');
  GetTarget := Lib.Symbol('gtk_selection_data_get_target');
  GetData := Lib.Symbol('gtk_selection_data_get_data');
  GetLength := Lib.Symbol('gtk_selection_data_get_length');
  Finish := Lib.Symbol('gtk_drag_finish');
  Timeout := Lib.Symbol('g_timeout_add');
  Main := Lib.Symbol('gtk_main');
  Quit := Lib.Symbol('gtk_main_quit');
  Require(Init(nil, nil) <> 0, 'GTK initialization failed');
  var Win := WindowNew(0);
  SetTitle(Win, 'GTKPeer');
  Decorate(Win, 0);
  MoveWindow(Win, 620, 80);
  SetSize(Win, 360, 240);
  var Area := EventBoxNew();
  Add(Win, Area);
  var Target := Default(TTarget);
  if Payload = 'files' then
  begin
    Target.Name := UriMime;
    Bytes := FileUris;
  end
  else
  begin
    Target.Name := TextMime;
    Bytes := DragText;
  end;
  if Direction = 'send' then
  begin
    SetSource(Area, Button1Mask, @Target, 1, CopyAction);
    Connect(Area, 'drag-data-get', @Sent, nil, nil, 0);
    Connect(Area, 'drag-end', @DragEnd, nil, nil, 0);
  end
  else
  begin
    SetDest(Area, AllDefaults, @Target, 1, CopyAction);
    Connect(Area, 'drag-data-received', @Received, nil, nil, 0);
  end;
  ShowAll(Win);
  Timeout(12000, @EndLoop, nil);
  Writeln('ready');
  Flush(Output);
  Main();
  Require(Success, 'XDND transfer failed or incorrect bytes');
  Writeln('GTK transfer passed');
end;

end.
