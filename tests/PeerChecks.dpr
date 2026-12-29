program PeerChecks;

uses
  System.StartUpCopy, System.Classes, System.SysUtils, System.Types, System.UITypes,
  System.Diagnostics, System.IOUtils, FMX.Forms, FMX.Platform, FMX.Types, FMX.Controls,
  FMX.Platform.Linux, FMX.Graphics, FMX.Edit, FMX.Objects, FireLinux.Api, FireLinux.Backend,
  FireLinux.Wayland.Platform, FireLinux.Clipboard, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  TReceiver = class
    Form: TForm;
    Edit: TEdit;
    Ends, Drops, Overs, Presses, Releases: Integer;
    Files: Boolean;
    procedure Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
    procedure DragEnd(Sender: TObject);
    procedure Over(Sender: TObject; const Data: TDragObject; const Point: TPointF; var Op: TDragOperation);
    procedure Drop(Sender: TObject; const Data: TDragObject; const Point: TPointF);
    procedure KeyDown(Sender: TObject; var Key: Word; var C: Char; Shift: TShiftState);
    procedure KeyUp(Sender: TObject; var Key: Word; var C: Char; Shift: TShiftState);
    procedure TestDrag;
    procedure TestKeys;
  end;

  [TestFixture]
  TPeerTests = class
  private
    R: TReceiver;
  public
    [Setup]
    procedure CreateWindow;
    [TearDown]
    procedure DestroyWindow;
    [Test]
    procedure Exchange;
  end;

const
  FileA = '/tmp/漢 字😀.txt';
  FileB = '/tmp/a#b%.png';
  UriMime = 'text/uri-list';

procedure Signal(const Value: string);
begin
  System.Writeln(Value);
  Flush(Output);
end;

function Payload: string;
begin
  Result := 'Привет 你好 😀' + StringOfChar('x', 1024 * 1024);
end;

procedure TReceiver.Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Single);
var
  Service: IFMXDragDropService;
begin
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXDragDropService, Service), 'Drag service');
  var Data := Default(TDragObject);
  Data.Source := Sender;
  if Files then
    Data.Files := [FileA, FileB]
  else
    Data.Data := Payload;
  Service.BeginDragDrop(Form, Data, nil);
  Signal('drag started');
end;

procedure TReceiver.DragEnd(Sender: TObject);
begin
  Inc(Ends);
end;

procedure TReceiver.Over(Sender: TObject; const Data: TDragObject; const Point: TPointF; var Op: TDragOperation);
begin
  Inc(Overs);
  Op := TDragOperation.Copy;
end;

procedure TReceiver.Drop(Sender: TObject; const Data: TDragObject; const Point: TPointF);
begin
  Inc(Drops);
  if Files then
    Assert.IsTrue((Length(Data.Files) = 2) and (Data.Files[0] = FileA) and (Data.Files[1] = FileB), 'XDND file URIs')
  else
    Assert.IsTrue(Data.Data.IsType<string> and (Data.Data.AsString = Payload), 'XDND text bytes');
end;

procedure TReceiver.TestDrag;
begin
  Files := ParamStr(3) = 'files';
  var Source := ParamStr(2) = 'send';
  var Area := TRectangle.Create(Form);
  Area.Parent := Form;
  Area.Align := TAlignLayout.Client;
  if Source then
  begin
    Area.OnMouseDown := Down;
    Area.OnDragEnd := DragEnd;
  end
  else
  begin
    Area.OnDragOver := Over;
    Area.OnDragDrop := Drop;
  end;
  Form.Show;
  Pump(120);
  Signal('ready');
  WaitFor(function: Boolean begin Result := Ends + Drops > 0 end, 'XDND completion', 10000);
  Pump(100);
  if Source then
    Assert.IsTrue((Ends = 1) and (Drops = 0), 'Single drag end')
  else
    Assert.IsTrue((Drops = 1) and (Overs > 0), 'Single drop after drag over');
end;

procedure TReceiver.KeyDown(Sender: TObject; var Key: Word; var C: Char; Shift: TShiftState);
begin
  if (Key = vkA) or (C = 'a') then
    Inc(Presses);
end;

procedure TReceiver.KeyUp(Sender: TObject; var Key: Word; var C: Char; Shift: TShiftState);
begin
  if Key = vkA then
    Inc(Releases);
end;

procedure TReceiver.TestKeys;
begin
  Edit := TEdit.Create(Form);
  Edit.Parent := Form;
  Edit.SetBounds(10, 10, 300, 50);
  Edit.OnKeyDown := KeyDown;
  Edit.OnKeyUp := KeyUp;
  Form.Show;
  Edit.SetFocus;
  WaitFor(function: Boolean begin Result := WlDisplay.KeyboardWindow = FormToWnd(Form) end, 'Wayland keyboard focus');
  Signal('ready');
  try
    if ParamStr(2) = 'focus' then
    begin
      WaitFor(function: Boolean begin Result := WlDisplay.KeyboardWindow = nil end, 'keyboard leave');
      var Held := Edit.Text;
      Assert.IsTrue((Held.Length >= 2) and (Held = StringOfChar('A', Held.Length)), 'Held Shift+A before focus loss');
      WaitFor(function: Boolean begin Result := FmuxGetKeyState() = 0 end, 'modifier release');
      Assert.IsTrue(Edit.Text = Held, 'Repeat continued without focus');
      WaitFor(function: Boolean begin Result := (Edit.Text = Held + 'a') and (Releases > 0) end,
        'normal input after focus returns');
    end
    else if ParamStr(2) = 'repeat' then
    begin
      WaitFor(function: Boolean begin Result := Releases > 0 end, 'release after repeat', 5000);
      var Count := Edit.Text.Length;
      Assert.IsTrue((Count >= 3) and (Presses >= 3) and (Releases = 1), 'Keyboard repeat and single release');
      Pump(400);
      Assert.IsTrue(Edit.Text = StringOfChar('a', Count), 'Repeat stopped on release');
    end
    else
    begin
      WaitFor(function: Boolean begin Result := Edit.Text = ParamStr(2) end, 'keyboard input', 5000);
      Pump(250);
      Assert.IsTrue(Edit.Text = ParamStr(2), 'Unexpected duplicate input');
    end;
    Assert.IsTrue(WlDisplay.ModState = 0, 'Stuck keyboard modifiers');
  finally
    System.Writeln('Text: ', Edit.Text, ', presses=', Presses, ', releases=', Releases, ', mods=', WlDisplay.ModState);
  end;
end;

procedure TestClipboard(Form: TForm);
var
  Pixels: TBytes;
  W, H: Integer;
begin
  var Mime := ParamStr(3);
  var FileName := ParamStr(4);
  Form.Show;
  WaitFor(function: Boolean begin Result := (WlDisplay.LastInputSerial <> 0) and
    (WlDisplay.KeyboardWindow = FormToWnd(Form)) end, 'clipboard focus and input serial');
  if ParamStr(2) = 'send' then
  begin
    if Mime = 'image/png' then
    begin
      var Colors: array[0..3] of Cardinal;
      Colors[0] := $FF123456;
      Colors[1] := $FF00FF00;
      Colors[2] := $FF765432;
      Colors[3] := $FFFF0000;
      SetImage(@Colors, 2, 2);
    end
    else if Mime = UriMime then
      WriteClipboard(Mime, TFile.ReadAllBytes(FileName))
    else
      SetText(TFile.ReadAllText(FileName, TEncoding.UTF8));
    Signal('ready');
    WaitFor(function: Boolean begin Result := TFile.Exists(FileName + '.done') end, 'external reader', 10000);
  end
  else
  begin
    WaitFor(function: Boolean begin Result := HasCustom(Mime) end, 'clipboard offer ' + Mime);
    if Mime = 'image/png' then
    begin
      Assert.IsTrue(ReadImage(W, H, Pixels) and (W = 2) and (H = 2) and (Length(Pixels) = 16), 'PNG dimensions');
      Assert.IsTrue((PCardinal(Pixels)^ = $FF123456) and (PCardinal(@Pixels[12])^ = $FFFF0000), 'PNG colors');
    end
    else if Mime = UriMime then
    begin
      Assert.IsTrue(ReadClipboard(Mime, Pixels), 'Clipboard URI read');
      Assert.IsTrue(TEncoding.UTF8.GetString(Pixels) = TFile.ReadAllText(FileName, TEncoding.UTF8), 'Clipboard URI bytes');
    end
    else
      Assert.IsTrue(GetText = TFile.ReadAllText(FileName, TEncoding.UTF8), 'Clipboard UTF-8 bytes');
  end;
end;

procedure TPeerTests.CreateWindow;
begin
  R := TReceiver.Create;
  R.Form := TForm.CreateNew(nil);
  R.Form.Caption := 'FireLinuxPeer';
  R.Form.BorderStyle := TFmxFormBorderStyle.None;
  R.Form.SetBounds(50, 80, 350, 240);
end;

procedure TPeerTests.DestroyWindow;
begin
  R.Form.Free;
  R.Free;
end;

procedure TPeerTests.Exchange;
begin
  Assert.IsTrue(Driver <> nil, 'Connected backend');
  if ParamStr(1) = 'drag' then
    R.TestDrag
  else if ParamStr(1) = 'keys' then
    R.TestKeys
  else if ParamStr(1) = 'clipboard' then
    TestClipboard(R.Form)
  else
  begin
    R.Form.Show;
    Pump(120);
    Assert.IsTrue(R.Form.Visible, 'Probe window');
    Signal('ready ' + Driver.ClassName);
    if ParamStr(1) = 'disconnect' then
    begin
      Pump(15000);
      raise Exception.Create('Display loss was not detected');
    end;
    Assert.IsTrue(ParamStr(1) = 'probe', 'Unknown mode');
  end;
end;

begin
  StartChecks;
  RequirePrivateDisplay;
  RunFixture(TPeerTests);
  if ExitCode = 0 then
    Signal('Peer checks passed');
end.
