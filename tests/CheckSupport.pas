unit CheckSupport;

interface

uses System.SysUtils, System.Classes, FMX.Forms;

procedure Pump(Millis: Integer);
procedure WaitFor(const Ready: TFunc<Boolean>; const Reason: string; Timeout: Integer = 3000);
procedure StartChecks;
procedure RequirePrivateDisplay;
function XWindowCount(PopupsOnly: Boolean): Integer;

implementation

uses System.Diagnostics, FireLinux.Backend, FireLinux.X11.Xlib, DUnitX.TestFramework;

type
  TUnhandled = class
    class procedure Fail(Sender: TObject; E: Exception);
  end;

class procedure TUnhandled.Fail(Sender: TObject; E: Exception);
begin
  System.Writeln(ErrOutput, 'Unhandled FMX exception: ', E.ClassName, ': ', E.Message);
  Halt(1);
end;

procedure RequirePrivateDisplay;
begin
  if GetEnvironmentVariable('FIRELINUX_PRIVATE_TEST') <> '1' then
    raise EInvalidOperation.Create('Requires an isolated test display');
end;

procedure StartChecks;
begin
  Application.Initialize;
  Application.OnException := TUnhandled.Fail;
  if Driver = nil then
    raise EInvalidOperation.Create('FireLinux driver not installed');
end;

function XWindowCount(PopupsOnly: Boolean): Integer;
var
  Display, Children: Pointer;
  Root, Parent: TXID;
  Count: Cardinal;
  Attr: TXWindowAttributes;
begin
  RequirePrivateDisplay;
  Result := 0;
  Display := XOpenDisplay(nil);
  Assert.IsNotNull(Display, 'X11 observer connection');
  try
    Children := nil;
    Assert.IsTrue(XQueryTree(Display, XRootWindow(Display, XDefaultScreen(Display)), @Root, @Parent,
      @Children, @Count) <> 0, 'XQueryTree');
    try
      if not PopupsOnly then
        Exit(Count);
      for var I := 0 to Integer(Count) - 1 do
      begin
        var Id := PXID(PByte(Children) + I * SizeOf(TXID))^;
        if (XGetWindowAttributes(Display, Id, Attr) <> 0) and (Attr.MapState = 2) and
          (Attr.OverrideRedirect <> 0) then
          Inc(Result);
      end;
    finally
      if Children <> nil then
        XFree(Children);
    end;
  finally
    XCloseDisplay(Display);
  end;
end;

procedure Pump(Millis: Integer);
begin
  var Clock := TStopwatch.StartNew;
  repeat
    Application.HandleMessage;
  until Clock.ElapsedMilliseconds >= Millis;
end;

procedure WaitFor(const Ready: TFunc<Boolean>; const Reason: string; Timeout: Integer);
begin
  var Clock := TStopwatch.StartNew;
  while not Ready() do
  begin
    if Clock.ElapsedMilliseconds >= Timeout then
      Assert.Fail('Timed out: ' + Reason);
    Application.HandleMessage;
  end;
end;

end.
