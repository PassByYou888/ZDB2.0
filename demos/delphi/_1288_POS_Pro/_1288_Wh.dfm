object Wh_Form: TWh_Form
  Left = 0
  Top = 0
  Caption = #20179#24211#26723#26696
  ClientHeight = 620
  ClientWidth = 940
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 940
    Height = 56
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 14
      Width = 120
      Height = 24
      Caption = #20179#24211#26723#26696
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 160
      Top = 20
      Width = 360
      Height = 17
      Caption = #24211#23384#25353#12300#21830#21697' + '#20179#24211#12301#35760#36134#65292#27599#20010#20179#24211#21333#29420#31639#22343#20215#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object btnNew: TButton
      Left = 560
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #26032#22686
      TabOrder = 0
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 656
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20445#23384
      TabOrder = 1
      OnClick = btnSaveClick
    end
    object btnToggle: TButton
      Left = 752
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20572#29992'/'#21551#29992
      TabOrder = 2
      OnClick = btnToggleClick
    end
    object btnClose: TButton
      Left = 848
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 3
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 640
    Top = 56
    Width = 300
    Height = 564
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblCode: TLabel
      Left = 16
      Top = 12
      Width = 60
      Height = 17
      Caption = #20179#24211#32534#30721
    end
    object lblName: TLabel
      Left = 16
      Top = 76
      Width = 60
      Height = 17
      Caption = #20179#24211#21517#31216
    end
    object lblKeeper: TLabel
      Left = 16
      Top = 140
      Width = 60
      Height = 17
      Caption = #20445#31649#20154
    end
    object lblAddr: TLabel
      Left = 16
      Top = 204
      Width = 60
      Height = 17
      Caption = #23384#25918#20301#32622
    end
    object lblStatus: TLabel
      Left = 16
      Top = 290
      Width = 270
      Height = 60
      AutoSize = False
      Caption = #25552#31034
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object edCode: TEdit
      Left = 16
      Top = 36
      Width = 266
      Height = 25
      TabOrder = 0
    end
    object edName: TEdit
      Left = 16
      Top = 100
      Width = 266
      Height = 25
      TabOrder = 1
    end
    object edKeeper: TEdit
      Left = 16
      Top = 164
      Width = 266
      Height = 25
      TabOrder = 2
    end
    object edAddr: TEdit
      Left = 16
      Top = 228
      Width = 266
      Height = 25
      TabOrder = 3
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 56
    Width = 640
    Height = 564
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 640
      Height = 564
      Align = alClient
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        60
        150
        80
        130
        80
        90
        50)
    end
  end
end
