{ Independent GDBus FileChooser peer, run on the private bus only. }
unit Host.Portal;

interface

procedure RunPortal(Version: Integer);

implementation

uses System.SysUtils, System.Classes, System.RegularExpressions, Host.Process;

const
  Destination = 'org.freedesktop.portal.Desktop';
  Root = '/org/freedesktop/portal/desktop';
  RequestInterface = 'org.freedesktop.portal.Request';
  Parameters = '<arg type="s"/><arg type="s"/><arg type="a{sv}"/><arg type="o" direction="out"/>';
  Contract = '<node><interface name="org.freedesktop.portal.FileChooser">' +
    '<property name="version" type="u" access="read"/>' +
    '<method name="OpenFile">' + Parameters + '</method><method name="SaveFile">' + Parameters + '</method>' +
    '</interface><interface name="org.freedesktop.portal.Request"><method name="Close"/>' +
    '<signal name="Response"><arg type="u"/><arg type="a{sv}"/></signal></interface></node>';

type
  TVTable = record
    Method, GetProperty, SetProperty: Pointer;
    Reserved: array[0..7] of Pointer;
  end;

var
  BusGet: function(Kind: Integer; Cancel, Error: Pointer): Pointer; cdecl;
  ParseNode: function(Xml: PAnsiChar; Error: Pointer): Pointer; cdecl;
  LookupInterface: function(Node: Pointer; Name: PAnsiChar): Pointer; cdecl;
  RegisterObject: function(Bus: Pointer; Path: PAnsiChar; Info, Table, Data, Release, Error: Pointer): Cardinal; cdecl;
  Call: function(Bus: Pointer; Dest, Path, Intf, Method: PAnsiChar; Params, ReplyType: Pointer;
    Flags, Timeout: Integer; Cancel, Error: Pointer): Pointer; cdecl;
  ReturnValue: procedure(Invocation, Value: Pointer); cdecl;
  ReturnError: procedure(Invocation: Pointer; Name, Detail: PAnsiChar); cdecl;
  Emit: function(Bus: Pointer; Dest, Path, Intf, Name: PAnsiChar; Params, Error: Pointer): Integer; cdecl;
  NewUInt: function(Value: Cardinal): Pointer; cdecl;
  Parse: function(Kind: Pointer; Text: PAnsiChar; Limit, Last, Error: Pointer): Pointer; cdecl;
  Child: function(Value: Pointer; Index: NativeUInt): Pointer; cdecl;
  Lookup: function(Value: Pointer; Key, Expected: PAnsiChar): Pointer; cdecl;
  GetString: function(Value: Pointer; Size: Pointer): PAnsiChar; cdecl;
  GetBoolean, GetUInt: function(Value: Pointer): Integer; cdecl;
  Equal: function(A, B: Pointer): Integer; cdecl;
  Unref: procedure(Value: Pointer); cdecl;
  Iterate: function(Context: Pointer; Block: Integer): Integer; cdecl;
  Bus, Node: Pointer;
  Table: TVTable;
  PortalVersion: Integer;

procedure LoadGio;
begin
  var Lib := TLibrary.Open('libgio-2.0.so.0');
  BusGet := Lib.Symbol('g_bus_get_sync');
  ParseNode := Lib.Symbol('g_dbus_node_info_new_for_xml');
  LookupInterface := Lib.Symbol('g_dbus_node_info_lookup_interface');
  RegisterObject := Lib.Symbol('g_dbus_connection_register_object');
  Call := Lib.Symbol('g_dbus_connection_call_sync');
  ReturnValue := Lib.Symbol('g_dbus_method_invocation_return_value');
  ReturnError := Lib.Symbol('g_dbus_method_invocation_return_dbus_error');
  Emit := Lib.Symbol('g_dbus_connection_emit_signal');
  NewUInt := Lib.Symbol('g_variant_new_uint32');
  Parse := Lib.Symbol('g_variant_parse');
  Child := Lib.Symbol('g_variant_get_child_value');
  Lookup := Lib.Symbol('g_variant_lookup_value');
  GetString := Lib.Symbol('g_variant_get_string');
  GetBoolean := Lib.Symbol('g_variant_get_boolean');
  GetUInt := Lib.Symbol('g_variant_get_uint32');
  Equal := Lib.Symbol('g_variant_equal');
  Unref := Lib.Symbol('g_variant_unref');
  Iterate := Lib.Symbol('g_main_context_iteration');
end;

function ValueOf(const Text: string): Pointer;
begin
  Result := Parse(nil, PAnsiChar(UTF8String(Text)), nil, nil, nil);
  Require(Result <> nil, 'Invalid GVariant: ' + Text);
end;

function AsString(Value: Pointer): string;
begin
  Require(Value <> nil, 'Missing string argument');
  try
    Result := UTF8ToString(GetString(Value, nil));
  finally
    Unref(Value);
  end;
end;

function Flag(Options: Pointer; Key: PAnsiChar): Boolean;
begin
  var Value := Lookup(Options, Key, 'b');
  if Value = nil then
    Exit(False);
  Result := GetBoolean(Value) <> 0;
  Unref(Value);
end;

procedure CheckOption(Options: Pointer; Key: PAnsiChar; const Expected: string);
begin
  var Actual := Lookup(Options, Key, nil);
  Require(Actual <> nil, 'Missing option ' + UTF8ToString(Key));
  var Reference := ValueOf(Expected);
  try
    Require(Equal(Actual, Reference) <> 0, 'Incorrect option ' + UTF8ToString(Key));
  finally
    Unref(Actual);
    Unref(Reference);
  end;
end;

function VersionProperty(Connection: Pointer; Sender, Path, Intf, Prop: PAnsiChar; Error, Data: Pointer): Pointer; cdecl;
begin
  Result := NewUInt(PortalVersion);
end;

procedure Reply(Invocation: Pointer; const Body: string);
begin
  var Value := ValueOf(Body);
  ReturnValue(Invocation, Value);
  Unref(Value);
end;

procedure Choose(Invocation, Options: Pointer; const Sender, Title: string; Save: Boolean);
const
  TextFilter = '(''Text'', [(uint32 0, ''*.txt'')])';
  AllFilter = '(''All'', [(uint32 0, ''*'')])';
  FileUri = 'file:///tmp/%D1%82%D0%B5%D1%81%D1%82%20%D1%84%D0%B0%D0%B9%D0%BB.txt';
var
  Uris, Extra: string;
  Status: Integer;

  procedure Respond(const Path: UTF8String);
  begin
    var Value := ValueOf(Format('(uint32 %d, {''uris'': <[%s]>%s})', [Status, Uris, Extra]));
    try
      Require(Emit(Bus, nil, PAnsiChar(Path), RequestInterface, 'Response', Value, nil) <> 0, 'Response failed');
    finally
      Unref(Value);
    end;
  end;

begin
  var Token := AsString(Lookup(Options, 'handle_token', 's'));
  Require(TRegEx.IsMatch(Token, '^[A-Za-z0-9_]+$'), 'Invalid handle token');
  var Path := Root + '/request/' + Sender.Substring(1).Replace('.', '_') + '/' + Token;
  Require((Save = (Title = 'save')) and (Flag(Options, 'directory') = (Title = 'folder')), 'Method or directory flag');
  Writeln('Request ', Title, ' ', Path);
  Flush(Output);
  if Title = 'abandon' then
  begin
    Require(RegisterObject(Bus, PAnsiChar(UTF8String(Path)), LookupInterface(Node, RequestInterface),
      @Table, nil, nil, nil) <> 0, 'Cannot export request');
    Reply(Invocation, '(objectpath ''' + Path + ''',)');
    Exit;
  end;
  Uris := QuotedStr(FileUri);
  if Title = 'single' then
  begin
    CheckOption(Options, 'filters', '[' + TextFilter + ', ' + AllFilter + ']');
    CheckOption(Options, 'current_filter', TextFilter);
    Extra := ', ''current_filter'': <' + AllFilter + '>';
  end
  else if Title = 'multi' then
  begin
    Require(Flag(Options, 'multiple'), 'Expected multiple selection');
    Uris := Uris + ', ''file:///tmp/a%25b.txt''';
  end
  else if Save then
  begin
    Require(AsString(Lookup(Options, 'current_name', 's')) = 'новый.txt', 'Save name');
    Uris := QuotedStr('file:///tmp/%D0%BD%D0%BE%D0%B2%D1%8B%D0%B9.txt');
  end
  else if Title = 'folder' then
    Uris := QuotedStr('file:///tmp/%D0%BA%D0%B0%D1%82%D0%B0%D0%BB%D0%BE%D0%B3')
  else if Title = 'invalid' then
    Uris := QuotedStr('file://remote/tmp/file');
  Status := 0;
  if Title = 'cancel' then
    Status := 1
  else if Title = 'error' then
    Status := 2;
  if Title = 'fast' then
    Respond(UTF8String(Path));
  Reply(Invocation, '(objectpath ''' + Path + ''',)');
  if Title <> 'fast' then
  begin
    TThread.Sleep(25);
    Respond(UTF8String(Path));
  end;
end;

procedure HandleMethod(Connection: Pointer; Sender, Path, Intf, Method: PAnsiChar;
  Params, Invocation, Data: Pointer); cdecl;
begin
  try
    if UTF8String(Method) = 'Close' then
    begin
      Writeln('Close ', UTF8ToString(Path));
      Flush(Output);
      ReturnValue(Invocation, nil);
      Exit;
    end;
    var Options := Child(Params, 2);
    try
      Choose(Invocation, Options, UTF8ToString(Sender), AsString(Child(Params, 1)), UTF8String(Method) = 'SaveFile');
    finally
      Unref(Options);
    end;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, 'Invalid request: ', E.Message);
      Flush(ErrOutput);
      ReturnError(Invocation, 'org.freedesktop.DBus.Error.InvalidArgs', PAnsiChar(UTF8String(E.Message)));
    end;
  end;
end;

procedure RunPortal(Version: Integer);
begin
  LoadGio;
  PortalVersion := Version;
  Bus := BusGet(2, nil, nil); // G_BUS_TYPE_SESSION
  Require(Bus <> nil, 'Unable to open private test bus');
  Node := ParseNode(Contract, nil);
  Require(Node <> nil, 'Invalid portal interface');
  Table.Method := @HandleMethod;
  Table.GetProperty := @VersionProperty;
  Require(RegisterObject(Bus, Root, LookupInterface(Node, 'org.freedesktop.portal.FileChooser'),
    @Table, nil, nil, nil) <> 0, 'Cannot export FileChooser');
  var Params := ValueOf('(''' + Destination + ''', uint32 4)');
  var Response := Call(Bus, 'org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
    'RequestName', Params, nil, 0, 3000, nil, nil);
  Unref(Params);
  Require(Response <> nil, 'RequestName failed');
  var Owner := Child(Response, 0);
  Require(GetUInt(Owner) = 1, 'FileChooser already owned');
  Unref(Owner);
  Unref(Response);
  Writeln('ready');
  Flush(Output);
  while True do
    Iterate(nil, 1);
end;

end.
