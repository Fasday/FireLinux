program DialogChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.UITypes, System.Diagnostics,
  FMX.Forms, FMX.Dialogs, FMX.Platform, FMX.Types, FMX.Edit, FireLinux.Api,
  FireLinux.DialogTypes, FireLinux.Dialogs, FireLinux.Portal, FireLinux.DBus,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TDialogTests = class
  public
    [TearDown]
    procedure ResetBackend;
    [Test]
    procedure CustomBackend;
    [Test]
    procedure PortalFiles;
    [Test]
    procedure ModalMessageAndInput;
  end;

  [TestFixture]
  TShutdownTests = class
  public
    [Test]
    procedure CancelPendingRequest;
  end;

  TTestBackend = class(TFireLinuxDialogBackend)
  public
    Accept: Boolean;
    FilesCalled, MessagesCalled, InputsCalled: Integer;
    function FileDialog(const Request: TFireLinuxFileDialogRequest; out Files: TArray<string>;
      var FilterIndex: Integer): Boolean; override;
    function MessageDialog(const Message: string; DialogType: TMsgDlgType; Buttons: TMsgDlgButtons;
      DefaultButton: TMsgDlgBtn): TModalResult; override;
    function InputQuery(const Caption: string; const Prompts: TArray<string>;
      var Values: TArray<string>): Boolean; override;
  end;
  TAutoClose = class
    ResultToReturn: TModalResult;
    StopApplication: Boolean;
    procedure Tick(Sender: TObject);
  end;

function TTestBackend.FileDialog(const Request: TFireLinuxFileDialogRequest; out Files: TArray<string>;
  var FilterIndex: Integer): Boolean;
begin
  Inc(FilesCalled);
  Assert.IsTrue(Request.Filters[0].Patterns[0] = '*.txt', 'Custom filter');
  Files := ['/tmp/свой диалог.txt'];
  FilterIndex := 2;
  Result := Accept;
end;

function TTestBackend.MessageDialog(const Message: string; DialogType: TMsgDlgType;
  Buttons: TMsgDlgButtons; DefaultButton: TMsgDlgBtn): TModalResult;
begin
  Inc(MessagesCalled);
  Assert.IsTrue(DefaultButton = TMsgDlgBtn.mbNo, 'Default button lost');
  Result := mrNo;
end;

function TTestBackend.InputQuery(const Caption: string; const Prompts: TArray<string>;
  var Values: TArray<string>): Boolean;
begin
  Inc(InputsCalled);
  Assert.IsTrue(Length(Prompts) = Length(Values), 'Input count');
  Values[0] := 'ответ';
  Result := Accept;
end;

procedure TDialogTests.CustomBackend;
var
  Obj: TTestBackend; Backend: IFireLinuxDialogBackend;
  Open: TOpenDialog; Sync: IFMXDialogServiceSync; Async: IFMXDialogServiceAsync;
  Values: TArray<string>; Done: Boolean;
begin
  Obj := TTestBackend.Create; Backend := Obj; Obj.Accept := True;
  SetFireLinuxDialogBackend(Backend);
  Open := TOpenDialog.Create(nil);
  try
    Open.Filter := 'Text|*.txt|All|*.*';
    Assert.IsTrue(Open.Execute, 'Custom open');
    Assert.IsTrue((Open.FileName = '/tmp/свой диалог.txt') and (Open.FilterIndex = 2), 'Custom filename');
    Obj.Accept := False;
    Assert.IsTrue(not Open.Execute, 'Custom cancel');
  finally Open.Free; end;
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXDialogServiceSync, Sync), 'Sync service');
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXDialogServiceAsync, Async), 'Async service');
  Assert.IsTrue(Sync.MessageDialogSync('test', TMsgDlgType.mtConfirmation, [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
    TMsgDlgBtn.mbNo, 0) = mrNo, 'Custom message');
  Values := ['original'];
  Assert.IsTrue(not Sync.InputQuerySync('test', ['prompt'], Values) and (Values[0] = 'original'), 'Input cancel preserves value');
  Obj.Accept := True;
  Assert.IsTrue(Sync.InputQuerySync('test', ['prompt'], Values) and (Values[0] = 'ответ'), 'Custom input');
  Done := False;
  Async.MessageDialogAsync('test', TMsgDlgType.mtConfirmation, [TMsgDlgBtn.mbYes, TMsgDlgBtn.mbNo],
    TMsgDlgBtn.mbNo, 0, procedure(const R: TModalResult)
    begin Assert.IsTrue(R = mrNo, 'Async message result'); Done := True; end);
  Assert.IsTrue(not Done, 'Async callback must be deferred');
  // Replacing the backend must keep an already queued request alive and on its original backend.
  SetFireLinuxDialogBackend(nil);
  CheckSynchronize(0);
  Assert.IsTrue(Done, 'Async message callback');
  SetFireLinuxDialogBackend(Backend);
  Done := False;
  Async.InputQueryAsync('test', ['prompt'], ['original'],
    procedure(const R: TModalResult; const AValues: array of string)
    begin Assert.IsTrue((R = mrOK) and (AValues[0] = 'ответ'), 'Async input result'); Done := True; end);
  CheckSynchronize(0);
  Assert.IsTrue(Done and (Obj.FilesCalled = 2) and (Obj.MessagesCalled = 2) and (Obj.InputsCalled = 3), 'Custom call counts');
  Obj.Accept := False;
  Done := False;
  Async.InputQueryAsync('test', ['prompt'], ['original'],
    procedure(const R: TModalResult; const AValues: array of string)
    begin Assert.IsTrue((R = mrCancel) and (AValues[0] = 'original'), 'Async cancel preserves values'); Done := True; end);
  CheckSynchronize(0);
  Assert.IsTrue(Done, 'Async cancel callback');
  SetFireLinuxDialogBackend(nil);
end;

procedure TDialogTests.PortalFiles;
var
  Open: TOpenDialog; Save: TSaveDialog;
  Request: TFireLinuxFileDialogRequest; Files: TArray<string>; Index: Integer;
  Buffer: array[0..15] of Char; Raised: Boolean; Watch: TStopwatch;
begin
  Open := TOpenDialog.Create(nil);
  Save := TSaveDialog.Create(nil);
  try
    Open.Filter := 'Text|*.txt|All|*.*'; Open.FilterIndex := 1;
    Open.InitialDir := '/tmp/каталог'; Open.Title := 'single';
    Assert.IsTrue(Open.Execute and (Open.FileName = '/tmp/тест файл.txt') and (Open.FilterIndex = 2), 'Portal unicode/filter');
    Open.Title := 'multi'; Open.Options := Open.Options + [TOpenOption.ofAllowMultiSelect];
    Assert.IsTrue(Open.Execute and (Open.Files.Count = 2) and (Open.Files[1] = '/tmp/a%b.txt'), 'Portal multiselect');
    Open.Title := 'cancel';
    Assert.IsTrue(not Open.Execute, 'Portal cancel');
    Save.Title := 'save'; Save.InitialDir := '/tmp/каталог'; Save.FileName := 'новый.txt'; Save.Filter := Open.Filter;
    Assert.IsTrue(Save.Execute and (Save.FileName = '/tmp/новый.txt'), 'Portal save');
    Open.Title := 'fast'; Open.Options := Open.Options - [TOpenOption.ofAllowMultiSelect];
    Assert.IsTrue(Open.Execute, 'Response before method reply');
    Open.Title := 'error';
    Assert.IsTrue(not Open.Execute, 'Portal response 2 cancels the request');
    Open.Title := 'invalid';
    Assert.IsTrue(not Open.Execute, 'Remote URI rejected');
    Index := 1; Buffer[0] := #0; Raised := False;
    try FmuxFilesDialog('single', 'Text|*.txt|All|*.*', '', '/tmp/каталог', @Buffer[0],
      Length(Buffer), Index, 1); except on E: EArgumentException do Raised := True; end;
    Assert.IsTrue(Raised and (Buffer[0] = #0) and (Index = 1), 'No filename truncation');
    Request := Default(TFireLinuxFileDialogRequest); Request.Kind := TFireLinuxFileDialogKind.SelectFolder;
    Request.Title := 'folder'; Index := 1;
    Assert.IsTrue(PortalFileDialog(Request, '', Files, Index, nil) and (Files[0] = '/tmp/каталог'), 'Portal folder');
    Request.Kind := TFireLinuxFileDialogKind.OpenFile; Request.Title := 'abandon';
    Watch := TStopwatch.StartNew; Raised := False;
    try PortalFileDialog(Request, '', Files, Index, function(const Fd, TimeoutMs: Integer): Boolean
      begin Result := Watch.ElapsedMilliseconds < 500; end);
    except on E: EDBusCancelled do Raised := True; end;
    Assert.IsTrue(Raised, 'Pending request cancellation');
  finally Open.Free; Save.Free; end;
end;

procedure TAutoClose.Tick(Sender: TObject);
var I: Integer; Form: TCommonCustomForm;
begin
  if StopApplication then
  begin Application.Terminate; Exit; end;
  for I := 0 to Screen.FormCount - 1 do
  begin
    Form := Screen.Forms[I];
    if Form.Visible then Form.ModalResult := ResultToReturn;
  end;
end;

procedure TShutdownTests.CancelPendingRequest;
var Timer: TTimer; Closer: TAutoClose; Open: TOpenDialog;
begin
  Timer := TTimer.Create(nil); Closer := TAutoClose.Create; Open := TOpenDialog.Create(nil);
  try
    Closer.StopApplication := True;
    Timer.Interval := 500; Timer.OnTimer := Closer.Tick; Timer.Enabled := True;
    Open.Title := 'abandon';
    Assert.IsTrue(not Open.Execute, 'App shutdown cancels the default backend request');
  finally Timer.Free; Closer.Free; Open.Free; end;
end;

procedure TDialogTests.ModalMessageAndInput;
var Timer: TTimer; Closer: TAutoClose; Sync: IFMXDialogServiceSync; Values: TArray<string>;
begin
  Timer := TTimer.Create(nil); Closer := TAutoClose.Create;
  try
    Closer.ResultToReturn := mrOK;
    Timer.Interval := 250; Timer.OnTimer := Closer.Tick; Timer.Enabled := True;
    TPlatformServices.Current.SupportsPlatformService(IFMXDialogServiceSync, Sync);
    Assert.IsTrue(Sync.MessageDialogSync('FMX message', TMsgDlgType.mtInformation, [TMsgDlgBtn.mbOK],
      TMsgDlgBtn.mbOK, 0) = mrOK, 'FMX modal message');
    Values := ['Unicode: Юникод'];
    Assert.IsTrue(Sync.InputQuerySync('FMX input', ['Value'], Values) and (Values[0] = 'Unicode: Юникод'), 'FMX modal input');
    Closer.ResultToReturn := mrCancel;
    Assert.IsTrue(not Sync.InputQuerySync('FMX cancel', ['Value'], Values) and
      (Values[0] = 'Unicode: Юникод'), 'FMX input cancellation');
  finally Timer.Free; Closer.Free; end;
end;

procedure TDialogTests.ResetBackend;
begin
  SetFireLinuxDialogBackend(nil);
end;

procedure RealPortal;
var Started: TStopwatch; Request: TFireLinuxFileDialogRequest; Files: TArray<string>; Index: Integer;
begin
  Request := Default(TFireLinuxFileDialogRequest); Request.Title := 'FireLinux portal smoke test'; Index := 1;
  Started := TStopwatch.StartNew;
  try
    PortalFileDialog(Request, '', Files, Index, function(const Fd, TimeoutMs: Integer): Boolean
      begin Application.ProcessMessages; Result := Started.ElapsedMilliseconds < 1500; end);
  except on E: EDBusCancelled do System.Writeln('Real portal opened and cancelled cleanly'); end;
end;

begin
  StartChecks;
  if ParamStr(1) = '--real-portal' then
    RealPortal
  else if ParamStr(1) = '--shutdown' then
    RunFixture(TShutdownTests)
  else
    RunFixture(TDialogTests);
end.
