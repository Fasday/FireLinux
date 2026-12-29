program FMXFileDialogChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.IOUtils, System.UITypes,
  Posix.Stdlib, FMX.Forms, FMX.Types, FMX.Controls, FMX.ListBox, FMX.Edit, FMX.Dialogs, FMUX.Api,
  FireLinux.Dialogs, FireLinux.DialogTypes, FireLinux.FileDialog, FireLinux.Desktop,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  TDialogDriver = class
  private
    FBusy: Boolean;
  public
    Action: TProc<TFireLinuxFileDialog>;
    NestedResult: TModalResult;
    NestedInput: string;
    Failure: string;
    Calls: Integer;
    procedure Tick(Sender: TObject);
  end;

  TDialogFixture = class
  protected
    Root: string;
    Driver: TDialogDriver;
    Timer: TTimer;
    Backend: IFireLinuxDialogBackend;
    Request: TFireLinuxFileDialogRequest;
    Files: TArray<string>;
    Index: Integer;
  public
    [Setup]
    procedure CreateDirectoryTree;
    [TearDown]
    procedure RemoveDirectoryTree;
  end;

  [TestFixture]
  TFileDialogTests = class(TDialogFixture)
  public
    [Test]
    procedure OpenAndMultiSelect;
    [Test]
    procedure FilterAndHiddenFiles;
    [Test]
    procedure NavigationAndTypedName;
    [Test]
    procedure SelectAndCreateFolder;
    [Test]
    procedure SaveAndConfirmOverwrite;
    [Test]
    procedure CancelPreservesFilter;
  end;

  [TestFixture]
  TFallbackTests = class(TDialogFixture)
  public
    [Test]
    procedure PortalFallback;
  end;

procedure SetEdit(Object_: TFmxObject; const Value: string);
var I: Integer;
begin
  if Object_ is TEdit then TEdit(Object_).Text := Value;
  for I := 0 to Object_.ChildrenCount - 1 do SetEdit(Object_.Children[I], Value);
end;

procedure TDialogDriver.Tick(Sender: TObject);
var I: Integer; Form: TCommonCustomForm;
begin
  for I := 0 to Screen.FormCount - 1 do
  begin
    Form := Screen.Forms[I];
    if not Form.Visible then Continue;
    if FBusy then
    begin
      if not (Form is TFireLinuxFileDialog) and (NestedResult <> mrNone) then
      begin
        if NestedInput <> '' then SetEdit(Form, NestedInput);
        Form.ModalResult := NestedResult;
      end;
    end
    else if Form is TFireLinuxFileDialog then
    begin
      // The timer can fire while ShowModal is still setting up the first layout.
      if Form.ModalResult <> mrNone then
        Continue;
      var Frame := CaptureWindow(Form);
      if Frame = nil then
        Continue;
      Frame.Free;
      Inc(Calls);
      FBusy := True;
      try
        try Action(TFireLinuxFileDialog(Form));
        except on E: Exception do begin Failure := E.Message; Form.ModalResult := mrCancel; end; end;
      finally FBusy := False; end;
      Exit;
    end;
  end;
end;

function FindItem(Dialog: TFireLinuxFileDialog; const Name: string): TListBoxItem;
var I: Integer;
begin
  Result := nil;
  for I := 0 to Dialog.FileList.Count - 1 do
    if (Dialog.FileList.ListItems[I].Text = Name) or (Dialog.FileList.ListItems[I].Text = Name + '/') then
      Exit(Dialog.FileList.ListItems[I]);
end;

procedure SelectItem(Dialog: TFireLinuxFileDialog; const Name: string);
var Item: TListBoxItem;
begin
  Item := FindItem(Dialog, Name);
  Assert.IsTrue(Item <> nil, 'Missing item: ' + Name);
  Item.IsSelected := True;
end;

procedure TFileDialogTests.OpenAndMultiSelect;
begin
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Assert.IsTrue(FindItem(Dialog, 'other.bin') = nil, 'Initial filter');
      Assert.IsTrue(FindItem(Dialog, '.hidden.txt') = nil, 'Hidden files default');
      Assert.IsTrue(Dialog.FileList.Height > 200, 'List layout height');
      Dialog.ClientWidth := 620; Dialog.ClientHeight := 440;
      Assert.IsTrue(Dialog.FileList.Width > 500, 'Resize list alignment');
      SelectItem(Dialog, 'тест файл.txt');
      Dialog.AcceptClick(nil);
    end;
  var Accepted := Backend.FileDialog(Request, Files, Index);
  Assert.AreEqual('', Driver.Failure, 'Open dialog callback');
  Assert.IsTrue(Accepted, 'FMX open');
  Assert.AreEqual(Root + '/тест файл.txt', Files[0], 'Selected file');
  Request.Multiple := True;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin SelectItem(Dialog, 'тест файл.txt'); SelectItem(Dialog, 'second.txt'); Dialog.AcceptClick(nil); end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Length(Files) = 2), 'FMX multiple');
  Assert.AreEqual('', Driver.Failure);
end;

procedure TFileDialogTests.FilterAndHiddenFiles;
begin
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Dialog.FilterCombo.ItemIndex := 1;
      Assert.IsTrue(FindItem(Dialog, 'other.bin') <> nil, 'Changed filter');
      Dialog.HiddenCheck.IsChecked := True;
      Assert.IsTrue(FindItem(Dialog, '.hidden.txt') <> nil, 'Show hidden');
      SelectItem(Dialog, 'other.bin'); Dialog.AcceptClick(nil);
    end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Index = 2) and (Files[0] = Root + '/other.bin'), 'Filter result');
  Assert.AreEqual('', Driver.Failure);
end;

procedure TFileDialogTests.NavigationAndTypedName;
begin
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Dialog.LocationEdit.Text := Root + '/подпапка'; Dialog.GoClick(nil);
      Assert.IsTrue(Dialog.CurrentFolder = Root + '/подпапка', 'Location navigation');
      Dialog.UpClick(nil); Assert.IsTrue(Dialog.CurrentFolder = Root, 'Parent navigation');
      Dialog.LocationEdit.Text := Root + '/missing-folder'; Dialog.GoClick(nil);
      Assert.IsTrue(Dialog.CurrentFolder = Root, 'Bad folder preserves listing');
      Dialog.NameEdit.Text := 'missing.txt'; Dialog.AcceptClick(nil);
      Assert.IsTrue(Dialog.ModalResult = mrNone, 'Nonexistent file rejected');
      Dialog.NameEdit.Text := 'тест файл.txt'; Dialog.AcceptClick(nil);
    end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root + '/тест файл.txt'), 'Navigation and typed name');
  Assert.AreEqual('', Driver.Failure);
end;

procedure TFileDialogTests.SelectAndCreateFolder;
begin
  Request.Kind := TFireLinuxFileDialogKind.SelectFolder;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Assert.IsTrue(not Dialog.NameRow.Visible, 'Folder hides file input');
      Assert.IsTrue(FindItem(Dialog, 'second.txt') = nil, 'Folder list excludes files');
      SelectItem(Dialog, 'подпапка'); Dialog.AcceptClick(nil);
    end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root + '/подпапка'), 'Selected folder');
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog) begin Dialog.AcceptClick(nil); end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root), 'Current folder');
  Driver.NestedResult := mrOK; Driver.NestedInput := 'созданная папка';
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Dialog.NewFolderClick(nil);
      Assert.IsTrue(Dialog.CurrentFolder = Root + '/созданная папка', 'New folder navigation');
      Dialog.AcceptClick(nil);
    end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and DirectoryExists(Root + '/созданная папка'), 'Create folder');
  Assert.AreEqual('', Driver.Failure);
end;

procedure TFileDialogTests.SaveAndConfirmOverwrite;
begin
  Request.Kind := TFireLinuxFileDialogKind.SaveFile;
  Request.InitialFile := 'новый.txt'; Request.ConfirmOverwrite := True;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog) begin Dialog.AcceptClick(nil); end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root + '/новый.txt') and
    not FileExists(Files[0]), 'Save selects path without writing');
  Request.InitialFile := 'second.txt'; Driver.NestedResult := mrNo;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin
      Dialog.AcceptClick(nil); Assert.IsTrue(Dialog.ModalResult = mrNone, 'Overwrite declined');
      Dialog.NameEdit.Text := 'replacement.txt'; Dialog.AcceptClick(nil);
    end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root + '/replacement.txt'), 'Overwrite declined then new name');
  Driver.NestedResult := mrYes;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog) begin Dialog.AcceptClick(nil); end;
  Assert.IsTrue(Backend.FileDialog(Request, Files, Index) and (Files[0] = Root + '/second.txt'), 'Overwrite accepted');
  Assert.AreEqual('', Driver.Failure);
end;

procedure TFileDialogTests.CancelPreservesFilter;
var
  Key: Word;
  KeyChar: WideChar;
begin
  Index := 2;
  Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
    begin Key := vkEscape; KeyChar := #0; Dialog.DialogKeyDown(nil, Key, KeyChar, []); end;
  var Accepted := Backend.FileDialog(Request, Files, Index);
  Assert.IsTrue(not Accepted and (Files = nil) and (Index = 2), 'Cancel preserves filter and returns no files');
  Assert.IsTrue(Driver.Failure = '', Driver.Failure);
end;

procedure FallbackChecks(const Root: string; Driver: TDialogDriver; FolderMode: Boolean);
var Open: TOpenDialog; Save: TSaveDialog; Directory: string;
begin
  SetFireLinuxDialogBackend(nil);
  if FolderMode then
  begin
    Driver.Action := procedure(Dialog: TFireLinuxFileDialog) begin Dialog.AcceptClick(nil); end;
    Directory := '';
    Assert.IsTrue(SelectDirectory('Folder fallback', Root, Directory) and (Directory = Root), 'Old portal folder fallback');
  end
  else
  begin
    Open := TOpenDialog.Create(nil);
    try
      Open.InitialDir := Root;
      Driver.Action := procedure(Dialog: TFireLinuxFileDialog)
        begin SelectItem(Dialog, 'тест файл.txt'); Dialog.AcceptClick(nil); end;
      Assert.IsTrue(Open.Execute and (Open.FileName = Root + '/тест файл.txt'), 'Missing portal fallback through TOpenDialog');
    finally Open.Free; end;
    Save := TSaveDialog.Create(nil);
    try
      Save.InitialDir := Root; Save.FileName := 'fallback-save.txt';
      Driver.Action := procedure(Dialog: TFireLinuxFileDialog) begin Dialog.AcceptClick(nil); end;
      Assert.IsTrue(Save.Execute and (Save.FileName = Root + '/fallback-save.txt'), 'Missing portal save fallback');
    finally Save.Free; end;
  end;
  Assert.IsTrue(Driver.Calls > 0, 'Fallback form was not shown');
  Assert.IsTrue(Driver.Failure = '', Driver.Failure);
end;

procedure TDialogFixture.CreateDirectoryTree;
var
  Id: TGUID;
begin
  CreateGUID(Id);
  Root := TPath.Combine(TPath.GetTempPath, 'fmx-file-dialog-' + GUIDToString(Id));
  TDirectory.CreateDirectory(Root + '/подпапка');
  TFile.WriteAllText(Root + '/тест файл.txt', 'test', TEncoding.UTF8);
  TFile.WriteAllText(Root + '/second.txt', 'test', TEncoding.UTF8);
  TFile.WriteAllText(Root + '/other.bin', 'test', TEncoding.UTF8);
  TFile.WriteAllText(Root + '/.hidden.txt', 'test', TEncoding.UTF8);
  Files := nil;
  Backend := TFireLinuxDialogBackend.Create;
  Request := Default(TFireLinuxFileDialogRequest);
  Request.Title := 'FMX File Dialog';
  Request.InitialFolder := Root;
  Request.Filters := [Default(TFireLinuxFileFilter), Default(TFireLinuxFileFilter)];
  Request.Filters[0].Name := 'Текст';
  Request.Filters[0].Patterns := ['*.txt'];
  Request.Filters[1].Name := 'Все файлы';
  Request.Filters[1].Patterns := ['*.*'];
  Request.FilterIndex := 1;
  Index := 1;
  Driver := TDialogDriver.Create;
  Timer := TTimer.Create(nil);
  Timer.Interval := 200;
  Timer.OnTimer := Driver.Tick;
  Timer.Enabled := True;
end;

procedure TDialogFixture.RemoveDirectoryTree;
begin
  FreeAndNil(Timer);
  FreeAndNil(Driver);
  Backend := nil;
  if TDirectory.Exists(Root) then
    TDirectory.Delete(Root, True);
end;

procedure TFallbackTests.PortalFallback;
var
  OldAddress: UTF8String;
begin
  if ParamStr(1) = '--fallback-version2' then FallbackChecks(Root, Driver, True)
  else if ParamStr(1) = '--fallback-missing' then FallbackChecks(Root, Driver, False)
  else if ParamStr(1) = '--fallback-no-bus' then
  begin
    OldAddress := UTF8String(GetEnvironmentVariable('DBUS_SESSION_BUS_ADDRESS'));
    setenv('DBUS_SESSION_BUS_ADDRESS', 'unix:path=/tmp/firelinux-nonexistent-bus', 1);
    try FallbackChecks(Root, Driver, False);
    finally
      if OldAddress <> '' then setenv('DBUS_SESSION_BUS_ADDRESS', PAnsiChar(OldAddress), 1)
      else unsetenv('DBUS_SESSION_BUS_ADDRESS');
    end;
  end
  else
    Assert.Fail('Unknown fallback mode: ' + ParamStr(1));
end;

begin
  StartChecks;
  if ParamStr(1).StartsWith('--fallback-') then
    RunFixture(TFallbackTests)
  else
    RunFixture(TFileDialogTests);
end.
