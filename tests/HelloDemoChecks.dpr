program HelloDemoChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.UITypes, System.Math,
  FMX.Forms, FMX.Dialogs, FMX.Objects, FMUX.Api,
  FireLinux.Dialogs, FireLinux.DialogTypes,
  HelloMain in '..\samples\Hello\HelloMain.pas',
  HelloWindow in '..\samples\Hello\HelloWindow.pas',
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  THelloTests = class
  private
    Form: THelloForm;
    Previous: IFireLinuxDialogBackend;
  public
    [Setup]
    procedure ShowForm;
    [TearDown]
    procedure CloseForm;
    [Test]
    procedure ControlsAndImages;
    [Test]
    procedure DialogBindings;
    [Test]
    procedure Resize;
  end;

  TDemoBackend = class(TFireLinuxDialogBackend)
  public
    Path: string;
    Accept: Boolean;
    Kind: TFireLinuxFileDialogKind;
    function FileDialog(const Request: TFireLinuxFileDialogRequest; out Files: TArray<string>;
      var FilterIndex: Integer): Boolean; override;
    function MessageDialog(const Message: string; DialogType: TMsgDlgType; Buttons: TMsgDlgButtons;
      DefaultButton: TMsgDlgBtn): TModalResult; override;
    function InputQuery(const Caption: string; const Prompts: TArray<string>;
      var Values: TArray<string>): Boolean; override;
  end;

function TDemoBackend.FileDialog(const Request: TFireLinuxFileDialogRequest; out Files: TArray<string>;
  var FilterIndex: Integer): Boolean;
begin Kind := Request.Kind; Files := [Path]; Result := Accept; end;

function TDemoBackend.MessageDialog(const Message: string; DialogType: TMsgDlgType;
  Buttons: TMsgDlgButtons; DefaultButton: TMsgDlgBtn): TModalResult;
begin Result := mrYes; end;

function TDemoBackend.InputQuery(const Caption: string; const Prompts: TArray<string>;
  var Values: TArray<string>): Boolean;
begin Values[0] := 'Ответ ✓'; Result := Accept; end;

procedure THelloTests.ShowForm;
begin
  Previous := GetFireLinuxDialogBackend;
  Form := THelloForm.Create(nil);
  Form.Show;
  Pump(200);
end;

procedure THelloTests.CloseForm;
begin
  Form.Free;
  SetFireLinuxDialogBackend(Previous);
  Previous := nil;
end;

procedure THelloTests.ControlsAndImages;
begin
  Assert.IsTrue((Form.DemoTabs.TabCount = 6) and (Form.PngImage.Bitmap.Width = 256) and
    (Form.JpegImage.Bitmap.Width = 256), 'Streamed tabs and image formats');
  Form.ClickButton.OnClick(Form.ClickButton);
  Assert.IsTrue(Form.CountLabel.Text.EndsWith('1'), 'Streamed button binding');
  Form.EditBox.Text := 'Unicode ✓'; Form.EditBox.OnChangeTracking(Form.EditBox);
  Assert.IsTrue(Form.EchoLabel.Text.EndsWith('Unicode ✓'), 'Streamed edit binding');
  Form.ProgressSlider.Value := 73;
  Assert.IsTrue(SameValue(Form.ProgressBar.Value, 73), 'Streamed slider binding');
  Form.DemoTabs.ActiveTab := Form.ImagesTab;
  Assert.IsTrue(Form.PulseAnimation.Enabled, 'Animation starts on image tab');
  Form.ImageOpacity.Value := 0.5;
  Assert.IsTrue(SameValue(Form.PngImage.Opacity, 0.5) and SameValue(Form.JpegImage.Opacity, 0.5), 'Image opacity binding');
  Form.DemoTabs.ActiveTab := Form.DialogsTab;
  Assert.IsTrue(not Form.PulseAnimation.Enabled, 'Hidden tab stops animation');
end;

procedure THelloTests.DialogBindings;
var
  Mock: TDemoBackend;
  Backend: IFireLinuxDialogBackend;
begin
  Assert.IsTrue(ParamStr(1) <> '', 'Pass the landscape.png fixture path');
  Form.DemoTabs.ActiveTab := Form.DialogsTab;
  Form.BackendCombo.ItemIndex := 1;
  Assert.IsTrue(GetFireLinuxDialogBackend <> Previous, 'Backend selector binding');
  Mock := TDemoBackend.Create; Backend := Mock; Mock.Accept := True; Mock.Path := ParamStr(1);
  SetFireLinuxDialogBackend(Backend);
  Form.OpenButton.OnClick(Form.OpenButton);
  Assert.IsTrue((Mock.Kind = TFireLinuxFileDialogKind.OpenFile) and Form.DialogResults.Text.Contains(Mock.Path), 'Open demo binding');
  Form.SaveButton.OnClick(Form.SaveButton);
  Assert.IsTrue((Mock.Kind = TFireLinuxFileDialogKind.SaveFile) and Form.DialogResults.Text.Contains(Mock.Path), 'Save demo binding');
  Form.FolderButton.OnClick(Form.FolderButton);
  Assert.IsTrue(Mock.Kind = TFireLinuxFileDialogKind.SelectFolder, 'Folder demo binding');
  Form.MessageButton.OnClick(Form.MessageButton);
  Assert.IsTrue(Form.DialogResults.Text.Contains(IntToStr(mrYes)), 'Message demo binding');
  Form.InputButton.OnClick(Form.InputButton);
  Assert.IsTrue(Form.DialogResults.Text.Contains('Ответ ✓'), 'Input demo binding');
  Mock.Accept := False; Form.OpenButton.OnClick(Form.OpenButton);
  Assert.IsTrue(Form.DialogResults.Text.Contains('отменено'), 'Demo cancellation');
  Mock.Accept := True; Form.ImageButton.OnClick(Form.ImageButton);
  Assert.IsTrue(Form.ImageStatusLabel.Text.Contains('256'), 'Image loading demo binding');
  Form.BackendCombo.ItemIndex := 0;
end;

procedure THelloTests.Resize;
begin
  Form.DemoTabs.ActiveTab := Form.DialogsTab;
  Pump(100);
  Form.ClientWidth := 760;
  Form.ClientHeight := 560;
  WaitFor(function: Boolean
    begin
      Result := (Form.DemoTabs.Width <= 760) and (Form.DialogResults.Width <= Form.DemoTabs.Width);
    end, 'Layout after resizing');
  Assert.AreEqual(760, Form.ClientWidth, 'Resized client width');
  Assert.AreEqual(560, Form.ClientHeight, 'Resized client height');
end;

begin
  StartChecks;
  RunFixture(THelloTests);
end.
