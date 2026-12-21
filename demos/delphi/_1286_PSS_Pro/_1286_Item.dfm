object Item_Form: TItem_Form
  Left = 0
  Top = 0
  Caption = #21830#21697#26723#26696
  ClientHeight = 640
  ClientWidth = 1040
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
    Width = 1040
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
      Caption = #21830#21697#26723#26696
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblSearch: TLabel
      Left = 160
      Top = 18
      Width = 60
      Height = 17
      Caption = #26597#25214
    end
    object edSearch: TEdit
      Left = 208
      Top = 14
      Width = 200
      Height = 25
      TabOrder = 0
      OnChange = edSearchChange
    end
    object btnNew: TButton
      Left = 560
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #26032#22686
      TabOrder = 1
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 656
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20445#23384
      TabOrder = 2
      OnClick = btnSaveClick
    end
    object btnToggle: TButton
      Left = 752
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20572#29992'/'#21551#29992
      TabOrder = 3
      OnClick = btnToggleClick
    end
    object btnClose: TButton
      Left = 848
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 4
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 710
    Top = 56
    Width = 330
    Height = 584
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
      Caption = #21830#21697#32534#30721
    end
    object lblName: TLabel
      Left = 16
      Top = 68
      Width = 60
      Height = 17
      Caption = #21830#21697#21517#31216
    end
    object lblSpec: TLabel
      Left = 16
      Top = 124
      Width = 60
      Height = 17
      Caption = #35268#26684#22411#21495
    end
    object lblUnit: TLabel
      Left = 16
      Top = 180
      Width = 60
      Height = 17
      Caption = #35745#37327#21333#20301
    end
    object lblCate: TLabel
      Left = 16
      Top = 236
      Width = 60
      Height = 17
      Caption = #21830#21697#20998#31867
    end
    object lblBarcode: TLabel
      Left = 16
      Top = 292
      Width = 60
      Height = 17
      Caption = #26465#30721
    end
    object lblPrice: TLabel
      Left = 16
      Top = 348
      Width = 60
      Height = 17
      Caption = #38144#21806#21333#20215
    end
    object lblLow: TLabel
      Left = 16
      Top = 404
      Width = 60
      Height = 17
      Caption = #23433#20840#24211#23384
    end
    object lblMemo: TLabel
      Left = 16
      Top = 460
      Width = 60
      Height = 17
      Caption = #22791#27880
    end
    object lblStock: TLabel
      Left = 16
      Top = 518
      Width = 300
      Height = 20
      Caption = #24635#24211#23384#65306'0'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblStatus: TLabel
      Left = 16
      Top = 546
      Width = 300
      Height = 17
      Caption = #25552#31034
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object edCode: TEdit
      Left = 16
      Top = 32
      Width = 296
      Height = 25
      TabOrder = 0
    end
    object edName: TEdit
      Left = 16
      Top = 88
      Width = 296
      Height = 25
      TabOrder = 1
    end
    object edSpec: TEdit
      Left = 16
      Top = 144
      Width = 296
      Height = 25
      TabOrder = 2
    end
    object edUnit: TEdit
      Left = 16
      Top = 200
      Width = 296
      Height = 25
      TabOrder = 3
    end
    object edCate: TEdit
      Left = 16
      Top = 256
      Width = 296
      Height = 25
      TabOrder = 4
    end
    object edBarcode: TEdit
      Left = 16
      Top = 312
      Width = 296
      Height = 25
      TabOrder = 5
    end
    object edPrice: TEdit
      Left = 16
      Top = 368
      Width = 296
      Height = 25
      TabOrder = 6
      Text = '0.00'
    end
    object edLow: TEdit
      Left = 16
      Top = 424
      Width = 296
      Height = 25
      TabOrder = 7
      Text = '0'
    end
    object edMemo: TEdit
      Left = 16
      Top = 480
      Width = 296
      Height = 25
      TabOrder = 8
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 56
    Width = 710
    Height = 584
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 710
      Height = 584
      Align = alClient
      ColCount = 9
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        64
        170
        96
        44
        66
        66
        74
        62
        58)
    end
  end
end
