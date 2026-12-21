object Bom_Form: TBom_Form
  Left = 0
  Top = 0
  Caption = 'BOM '#32500#25252
  ClientHeight = 700
  ClientWidth = 1140
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1140
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 120
      Height = 28
      Caption = 'BOM '#32500#25252
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 1100
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#32500#25252#27597#20214#30340#29992#26009#28165#21333#65288#37197#26041#65289#12290#24038#26639#28857#36873#19968#26465' BOM'#65292#21491#19979#34920#26684#30452#25509#25913#32452#20214#19982#29992#37327#65307#8220#20445#23384' BOM'#8221#25972#20307#20889#20837#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlHead: TPanel
    Left = 0
    Top = 64
    Width = 1140
    Height = 84
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblMat: TLabel
      Left = 12
      Top = 3
      Width = 60
      Height = 17
      Caption = #27597#20214
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblVer: TLabel
      Left = 274
      Top = 3
      Width = 40
      Height = 17
      Caption = #29256#26412
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblQty: TLabel
      Left = 344
      Top = 3
      Width = 70
      Height = 17
      Caption = #22522#20934#25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMemo: TLabel
      Left = 448
      Top = 3
      Width = 40
      Height = 17
      Caption = #22791#27880
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 12
      Top = 58
      Width = 620
      Height = 17
      Caption = #25552#31034#65306#32452#20214#32534#30721#24517#39035#26159#29289#26009#26723#26696#37324#24050#26377#30340#32534#30721#65307#25439#32791#22635#30334#20998#25968#65292#22635' 3 '#21363' 3%'#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object cbMat: TComboBox
      Left = 12
      Top = 24
      Width = 250
      Height = 25
      Style = csDropDownList
      TabOrder = 0
    end
    object edVer: TEdit
      Left = 274
      Top = 24
      Width = 56
      Height = 25
      TabOrder = 1
    end
    object edQty: TEdit
      Left = 344
      Top = 24
      Width = 90
      Height = 25
      TabOrder = 2
    end
    object edMemo: TEdit
      Left = 448
      Top = 24
      Width = 280
      Height = 25
      TabOrder = 3
    end
    object chkEnabled: TCheckBox
      Left = 742
      Top = 28
      Width = 52
      Height = 20
      Caption = #21551#29992
      TabOrder = 4
    end
    object btnNew: TButton
      Left = 800
      Top = 22
      Width = 100
      Height = 32
      Caption = #26032#24314' BOM'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 5
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 908
      Top = 22
      Width = 100
      Height = 32
      Caption = #20445#23384' BOM'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 6
      OnClick = btnSaveClick
    end
    object btnCalc: TButton
      Left = 1016
      Top = 22
      Width = 104
      Height = 32
      Caption = #25104#26412#39044#35272
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 7
      OnClick = btnCalcClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 670
    Width = 1140
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1140
      Height = 30
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 5
      Margins.Right = 12
      Margins.Bottom = 5
      AutoSize = False
      Caption = #23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pnlLeft: TPanel
    Left = 0
    Top = 148
    Width = 360
    Height = 522
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblListCap: TLabel
      Left = 12
      Top = 12
      Width = 336
      Height = 22
      Align = alTop
      Caption = #24050#26377' BOM'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgList: TStringGrid
      Left = 12
      Top = 34
      Width = 336
      Height = 476
      Align = alClient
      ColCount = 5
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgListSelectCell
      ColWidths = (
        150
        44
        66
        50
        46)
    end
  end
  object pnlLines: TPanel
    Left = 360
    Top = 148
    Width = 780
    Height = 522
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 4
    object lblLinesCap: TLabel
      Left = 12
      Top = 12
      Width = 756
      Height = 22
      Align = alTop
      Caption = #32452#20214#26126#32454#65288#21487#30452#25509#32534#36753#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgLines: TStringGrid
      Left = 12
      Top = 34
      Width = 756
      Height = 476
      Align = alClient
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 13
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goEditing]
      TabOrder = 0
      OnSetEditText = sgLinesSetEditText
      ColWidths = (
        36
        130
        200
        90
        80
        90)
    end
  end
end
