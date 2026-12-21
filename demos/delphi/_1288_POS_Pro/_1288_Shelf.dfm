object Shelf_Form: TShelf_Form
  Left = 0
  Top = 0
  Caption = #36135#26550#19982#38472#21015
  ClientHeight = 680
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
      Width = 120
      Height = 24
      Caption = #36135#26550#19982#38472#21015
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 170
      Top = 22
      Width = 60
      Height = 17
      Caption = #26597#25214
    end
    object edSearch: TEdit
      Left = 216
      Top = 18
      Width = 220
      Height = 26
      TabOrder = 0
      TextHint = #36135#26550#32534#30721' / '#21830#21697#32534#30721' / '#21517#31216
      OnChange = edSearchChange
    end
    object btnRefill: TButton
      Left = 640
      Top = 17
      Width = 120
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #34917#36135#28165#21333
      TabOrder = 1
      OnClick = btnRefillClick
    end
    object btnClose: TButton
      Left = 770
      Top = 17
      Width = 100
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 2
    end
  end
  object pnlRight: TPanel
    Left = 760
    Top = 64
    Width = 420
    Height = 616
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblShelfCap: TLabel
      Left = 16
      Top = 8
      Width = 60
      Height = 17
      Caption = #36135#26550#26723#26696
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblCode: TLabel
      Left = 16
      Top = 40
      Width = 60
      Height = 17
      Caption = #36135#26550#32534#30721
    end
    object lblName: TLabel
      Left = 16
      Top = 76
      Width = 60
      Height = 17
      Caption = #36135#26550#21517#31216
    end
    object lblZone: TLabel
      Left = 16
      Top = 112
      Width = 60
      Height = 17
      Caption = #28201#21306
    end
    object lblAddr: TLabel
      Left = 16
      Top = 148
      Width = 60
      Height = 17
      Caption = #20301#32622
    end
    object lblSlotCap: TLabel
      Left = 16
      Top = 222
      Width = 100
      Height = 17
      Caption = #36135#20301#65288#19978#26550#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblItemCode: TLabel
      Left = 16
      Top = 254
      Width = 60
      Height = 17
      Caption = #21830#21697#32534#30721
    end
    object lblFace: TLabel
      Left = 16
      Top = 290
      Width = 40
      Height = 17
      Caption = #25490#38754
    end
    object lblMin: TLabel
      Left = 160
      Top = 290
      Width = 40
      Height = 17
      Caption = #19979#38480
    end
    object lblMax: TLabel
      Left = 290
      Top = 290
      Width = 40
      Height = 17
      Caption = #19978#38480
    end
    object edCode: TEdit
      Left = 90
      Top = 36
      Width = 130
      Height = 26
      TabOrder = 0
    end
    object edName: TEdit
      Left = 90
      Top = 72
      Width = 300
      Height = 26
      TabOrder = 1
    end
    object edZone: TEdit
      Left = 90
      Top = 108
      Width = 130
      Height = 26
      TabOrder = 2
      TextHint = #24120#28201' / '#20919#34255' / '#20919#20923
    end
    object edAddr: TEdit
      Left = 90
      Top = 144
      Width = 300
      Height = 26
      TabOrder = 3
    end
    object btnSaveShelf: TButton
      Left = 16
      Top = 178
      Width = 374
      Height = 32
      Caption = #20445#23384#36135#26550
      TabOrder = 4
      OnClick = btnSaveShelfClick
    end
    object edItemCode: TEdit
      Left = 100
      Top = 250
      Width = 290
      Height = 26
      TabOrder = 5
      TextHint = #25195#21830#21697#26465#30721#25110#36755#32534#30721
    end
    object edFace: TEdit
      Left = 66
      Top = 286
      Width = 70
      Height = 26
      TabOrder = 6
      Text = '1'
    end
    object edMin: TEdit
      Left = 210
      Top = 286
      Width = 70
      Height = 26
      TabOrder = 7
      Text = '10'
    end
    object edMax: TEdit
      Left = 340
      Top = 286
      Width = 64
      Height = 26
      TabOrder = 8
      Text = '30'
    end
    object btnSaveSlot: TButton
      Left = 16
      Top = 322
      Width = 180
      Height = 32
      Caption = #25918#21040#24403#21069#36135#26550
      TabOrder = 9
      OnClick = btnSaveSlotClick
    end
    object btnDelSlot: TButton
      Left = 210
      Top = 322
      Width = 180
      Height = 32
      Caption = #25764#19979#36135#20301
      TabOrder = 10
      OnClick = btnDelSlotClick
    end
    object memo: TMemo
      Left = 16
      Top = 366
      Width = 374
      Height = 238
      Font.Charset = GB2312_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 11
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 64
    Width = 760
    Height = 616
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sgSlots: TStringGrid
      Left = 0
      Top = 0
      Width = 760
      Height = 616
      Align = alClient
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSlotsSelectCell
      ColWidths = (
        90
        240
        70
        70
        70
        80
        110)
    end
  end
end
