program ComponentChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.DateUtils, FMX.Forms, FMX.Types, FMX.Controls, FMX.Graphics, FMX.Grid,
  FMX.Grid.Style, FMX.ListView, FMX.ListView.Types, FMX.ListView.Appearances, FMX.TreeView,
  FMX.Calendar, FMX.Memo, FMX.Memo.Types, FMX.Edit, FMX.Platform.Linux,
  FireLinux.Backend, FireLinux.Api, FireLinux.Desktop, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TControlsTests = class
  public
    [Test]
    procedure SelectionAndRemap;
  end;

procedure CheckFrame(Form: TForm);
var
  Data: TBitmapData;
begin
  Pump(220);
  var Image := CaptureWindow(Form);
  try
    Assert.IsTrue((Image <> nil) and (Image.Width = Round(Form.ClientWidth * Form.Handle.Scale)) and
      (Image.Height = Round(Form.ClientHeight * Form.Handle.Scale)), 'Client frame size');
    Assert.IsTrue(Image.Map(TMapAccess.Read, Data), 'Map frame');
    try
      var Changed := 0;
      var First := Data.GetPixel(0, 0);
      for var Y := 0 to (Image.Height - 1) div 5 do
        for var X := 0 to (Image.Width - 1) div 5 do
          if Data.GetPixel(X * 5, Y * 5) <> First then
            Inc(Changed);
      Assert.IsTrue(Changed > 100, 'Blank component frame');
    finally
      Image.Unmap(Data);
    end;
  finally
    Image.Free;
  end;
end;

procedure TControlsTests.SelectionAndRemap;
begin
  var Before := Screen.FormCount;
  var Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(30, 40, 940, 640);
    var Grid := TStringGrid.Create(Form);
    Grid.Parent := Form;
    Grid.SetBounds(10, 10, 420, 230);
    for var I := 1 to 3 do
      Grid.AddObject(TStringColumn.Create(Grid));
    Grid.RowCount := 100;
    Grid.Cells[1, 86] := 'Цена € 你好';
    var List := TListView.Create(Form);
    List.Parent := Form;
    List.SetBounds(445, 10, 200, 230);
    List.BeginUpdate;
    try
      for var I := 0 to 249 do
        List.Items.Add.Text := 'Строка ' + IntToStr(I);
    finally
      List.EndUpdate;
    end;
    var Tree := TTreeView.Create(Form);
    Tree.Parent := Form;
    Tree.SetBounds(10, 250, 240, 240);
    var Root := TTreeViewItem.Create(Tree);
    Root.Parent := Tree;
    Root.Text := 'Root';
    var Child := TTreeViewItem.Create(Tree);
    Child.Parent := Root;
    Child.Text := '子节点';
    var Calendar := TCalendar.Create(Form);
    Calendar.Parent := Form;
    Calendar.SetBounds(275, 250, 310, 270);
    Calendar.Date := EncodeDate(2024, 2, 29);
    var Memo := TMemo.Create(Form);
    Memo.Parent := Form;
    Memo.SetBounds(655, 10, 240, 220);
    Memo.Lines.Text := 'Привет 😀' + sLineBreak + 'العربية' + sLineBreak + '你好';
    Form.Show;
    CheckFrame(Form);
    Grid.Row := 86;
    Grid.ColumnIndex := 1;
    List.ItemIndex := 187;
    List.ScrollTo(187);
    Root.IsExpanded := True;
    Tree.Selected := Child;
    Memo.SetFocus;
    Memo.SelStart := 7;
    Memo.SelLength := 2;
    Assert.IsTrue(Memo.SelText = '😀', 'Supplementary Unicode selection');
    Memo.Replace(Memo.SelStart, Memo.SelLength, 'мир');
    Form.Width := 990;
    CheckFrame(Form);
    Form.Hide;
    Form.Show;
    CheckFrame(Form);
    Assert.IsTrue((Grid.Row = 86) and (Grid.ColumnIndex = 1) and (Grid.Cells[1, 86] = 'Цена € 你好'), 'Grid selection and Unicode');
    Assert.IsTrue((List.ItemIndex = 187) and (List.Items[187].Text = 'Строка 187'), 'List view selection');
    Assert.IsTrue((Tree.Selected = Child) and Root.IsExpanded and (Child.Text = '子节点'), 'Tree selection');
    Assert.IsTrue(SameDate(Calendar.Date, EncodeDate(2024, 2, 29)), 'Calendar leap date');
    Assert.IsTrue((Memo.Lines[0] = 'Привет мир') and (Memo.Lines[1] = 'العربية') and (Memo.Lines[2] = '你好'), 'Memo lines');
  finally
    Form.Free;
  end;
  Pump(100);
  Assert.AreEqual(Before, Screen.FormCount, 'Forms retained by controls');
end;

begin
  StartChecks;
  RequirePrivateDisplay;
  RunFixture(TControlsTests);
end.
