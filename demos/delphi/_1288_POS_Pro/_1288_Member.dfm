object Member_Form: TMember_Form
  Left = 0
  Top = 0
  Caption = #20250#21592
  ClientHeight = 640
  ClientWidth = 1180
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
    Width = 1180
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 16
      Width = 60
      Height = 24
      Caption = #20250#21592
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 110
      Top = 22
      Width = 60
      Height = 17
      Caption = #26597#25214
    end
    object edSearch: TEdit
      Left = 156
      Top = 18
      Width = 220
      Height = 26
      TabOrder = 0
      TextHint = #21345#21495' / '#22995#21517' / '#30005#35805
      OnChange = edSearchChange
    end
    object btnNew: TButton
      Left = 620
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #26032#22686
      TabOrder = 1
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 716
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20445#23384
      TabOrder = 2
      OnClick = btnSaveClick
    end
    object btnExport: TButton
      Left = 812
      Top = 17
      Width = 110
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #23548#20986#20250#21592
      TabOrder = 3
      OnClick = btnExportClick
    end
    object btnClose: TButton
      Left = 928
      Top = 17
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 4
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 800
    Top = 64
    Width = 380
    Height = 576
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblCard: TLabel
      Left = 16
      Top = 14
      Width = 60
      Height = 17
      Caption = #21345#21495
    end
    object lblName: TLabel
      Left = 16
      Top = 50
      Width = 60
      Height = 17
      Caption = #22995#21517
    end
    object lblPhone: TLabel
      Left = 16
      Top = 86
      Width = 60
      Height = 17
      Caption = #30005#35805
    end
    object lblLevel: TLabel
      Left = 16
      Top = 122
      Width = 60
      Height = 17
      Caption = #31561#32423
    end
    object lblDisc: TLabel
      Left = 16
      Top = 158
      Width = 60
      Height = 17
      Caption = #25240#25187#29575
    end
    object lblDiscHint: TLabel
      Left = 186
      Top = 158
      Width = 170
      Height = 17
      Caption = '100 '#19981#25171#25240#65292'90 '#20026' 9 '#25240
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblPointsCap: TLabel
      Left = 16
      Top = 196
      Width = 40
      Height = 17
      Caption = #31215#20998
    end
    object lblPoints: TLabel
      Left = 66
      Top = 190
      Width = 80
      Height = 26
      AutoSize = False
      Caption = '0'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -16
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblBalCap: TLabel
      Left = 160
      Top = 196
      Width = 40
      Height = 17
      Caption = #20648#20540
    end
    object lblBal: TLabel
      Left = 206
      Top = 190
      Width = 150
      Height = 26
      AutoSize = False
      Caption = '0.00'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -16
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblTopup: TLabel
      Left = 16
      Top = 232
      Width = 60
      Height = 17
      Caption = #20805#20540
    end
    object lblMemo: TLabel
      Left = 16
      Top = 268
      Width = 60
      Height = 17
      Caption = #22791#27880
    end
    object lblStatus: TLabel
      Left = 16
      Top = 306
      Width = 344
      Height = 150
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
    object edCard: TEdit
      Left = 90
      Top = 10
      Width = 150
      Height = 26
      TabOrder = 0
      TextHint = #21047#23454#20307#21345#25110#36755#21345#21495
    end
    object edName: TEdit
      Left = 90
      Top = 46
      Width = 270
      Height = 26
      TabOrder = 1
    end
    object edPhone: TEdit
      Left = 90
      Top = 82
      Width = 270
      Height = 26
      TabOrder = 2
    end
    object cbLevel: TComboBox
      Left = 90
      Top = 118
      Width = 120
      Height = 25
      Style = csDropDownList
      TabOrder = 3
    end
    object edDisc: TEdit
      Left = 90
      Top = 154
      Width = 80
      Height = 26
      TabOrder = 4
      Text = '100'
    end
    object edTopup: TEdit
      Left = 90
      Top = 228
      Width = 110
      Height = 26
      TabOrder = 5
      TextHint = #20805#22810#23569
    end
    object btnTopup: TButton
      Left = 210
      Top = 226
      Width = 150
      Height = 30
      Caption = #20805#20540#20837#21345
      TabOrder = 6
      OnClick = btnTopupClick
    end
    object edMemo: TEdit
      Left = 90
      Top = 264
      Width = 270
      Height = 26
      TabOrder = 7
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 64
    Width = 800
    Height = 576
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 800
      Height = 576
      Align = alClient
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        90
        120
        130
        70
        70
        80
        100)
    end
  end
end
