program FMXWindowChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Diagnostics, FMX.Forms, FMX.Types, FMX.Graphics, FMX.Platform, FMX.Platform.Linux,
  FireLinux.Api, FireLinux.Backend, FireLinux.Wayland.Platform,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TFormBorderTests = class
  public
    [TestCase('None', '0')]
    [TestCase('Single', '1')]
    [TestCase('Sizeable', '2')]
    [TestCase('ToolWindow', '3')]
    [TestCase('SizeToolWin', '4')]
    procedure ConstraintsAndIcons(Index: Integer);
  end;

procedure TFormBorderTests.ConstraintsAndIcons(Index: Integer);
var
  Form: TForm;
  Service: IFMXWindowConstraintsService;
  W: TWlWindow;
  Style: TFmxFormBorderStyle;
  Bitmap: TBitmap;
  Stream: TMemoryStream;
begin
  Assert.IsTrue(Driver.IsWayland, 'FMXWindowChecks requires Wayland');
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXWindowConstraintsService, Service),
    'FMX constraints service registered');
  Style := TFmxFormBorderStyle(Index);
  Form := TForm.CreateNew(nil);
  try
    Form.BorderStyle := Style;
    Form.Caption := 'Настройки окна 你好';
    Form.SetBounds(40,40,400,300);
    Form.Constraints.MinWidth := 200;
    Form.Constraints.MinHeight := 150;
    Form.Constraints.MaxWidth := 600;
    Form.Constraints.MaxHeight := 500;
    Form.Show;
    Pump(100);
    W := TWlWindow(TLinuxWindowHandle(Form.Handle).Window);
    Assert.IsTrue(W.Mapped, 'FMX form mapped');
    Assert.IsTrue((Abs(Form.Width - 400) < 1) and (Abs(Form.Height - 300) < 1), 'Requested outer bounds preserved');
    Assert.IsTrue((Abs(W.Width + W.DecorationInsets.Left + W.DecorationInsets.Right - Form.Width) < 1) and
      (Abs(W.Height + W.DecorationInsets.Top + W.DecorationInsets.Bottom - Form.Height) < 1),
      'Decoration negotiation preserves outer FMX bounds');
    Assert.IsTrue(W.Title = Form.Caption, 'Unicode caption');
    Assert.IsTrue(W.Borderless = (Style = TFmxFormBorderStyle.None), 'FMX border style forwarded');
    Form.Caption := 'Новый заголовок';
    Assert.IsTrue(W.Title = Form.Caption, 'Runtime caption');
    Form.Constraints.MaxWidth := 550;
    Form.BorderIcons := [TBorderIcon.biSystemMenu];
    Pump(100);
    W := TWlWindow(TLinuxWindowHandle(Form.Handle).Window);
    Assert.IsTrue(W.Mapped, 'Form recreated after BorderIcons change');
    Bitmap := TBitmap.Create(20,12);
    Stream := TMemoryStream.Create;
    try
      Bitmap.Clear($FF4488CC);
      Bitmap.SaveToStream(Stream);
      FmuxSetWindowIcon(TLinuxWindowHandle(Form.Handle).Window, Stream.Memory, Stream.Size);
      Pump(100);
      FmuxSetWindowIcon(TLinuxWindowHandle(Form.Handle).Window, nil, 0);
    finally Stream.Free; Bitmap.Free; end;
    Form.Hide;
    Form.Show;
    Pump(100);
    Assert.IsTrue(W.Mapped, 'FMX form remapped');
  finally Form.Free; end;
end;

begin
  StartChecks;
  RunFixture(TFormBorderTests);
end.
